# frozen_string_literal: true

# A request to quote a local post (FEP-044f). Quotes allowed by the policy of
# the post are approved automatically with an `Accept` carrying a
# `QuoteAuthorization`; others are refused with a `Reject`.
class ActivityPub::Activity::QuoteRequest < ActivityPub::Activity
  include Payloadable

  # How long requests about a quoting post whose quote is not linked yet are
  # retried, as the quote may still be being processed
  RECENT_INSTRUMENT_DELAY = 10.minutes

  def perform
    return if non_matching_uri_hosts?(@account.uri, @json['id']) || instrument_uri.blank?

    # The quoting post is the requester's own, so it must be on its server
    return if non_matching_uri_hosts?(@account.uri, instrument_uri)

    quoted_status = status_from_uri(object_uri)
    return if quoted_status.nil? || !quoted_status.account.local? || !quoted_status.distributable? || quoted_status.reblog?

    status = status_from_uri(instrument_uri)
    ensure_quote_linked!(status)
    quote  = status.quote if matching_quote?(status, quoted_status)

    if quote&.revoked?
      # A quote the author revoked stays revoked, even if requested again
      reject_quote_request!(quoted_status, quote)
    elsif StatusPolicy.new(@account, quoted_status).quote?
      accept_quote_request!(quoted_status, status)
    else
      # Unlike upstream, also revoke a quote accepted before the policy
      # started refusing it, e.g. before the author blocked the requester
      RevokeQuoteService.new.call(quote) if quote&.accepted?
      reject_quote_request!(quoted_status, quote)
    end
  end

  private

  def accept_quote_request!(quoted_status, status)
    # The quoting post may have arrived before the request, be inlined in it,
    # or still need to be fetched
    status ||= fetch_instrument(quoted_status)

    # The request usually arrives together with the Create of the quoting
    # post, whose processing may hold the lock this fetch needs. Raise so that
    # the request is retried later, as upstream does, instead of leaving the
    # quote pending on the other server forever.
    raise Mastodon::RaceConditionError, "Quoting post #{instrument_uri} is not available yet" if status.nil?

    # Sanity check
    ensure_quote_linked!(status)
    return unless matching_quote?(status, quoted_status)

    quote = status.quote
    return reject_quote_request!(quoted_status, quote) if quote.revoked?

    # Unlike upstream, a request for a quote which has already been accepted
    # only gets the `Accept` again
    unless quote.accepted?
      quote.ensure_quoted_access
      update_quote!(quote) { quote.accept! }

      # Ensure local followers get to see the post updated with approval
      DistributionWorker.perform_async(status.id, { 'update' => true, 'skip_notifications' => true })

      # Ensure the user is notified, once
      LocalNotificationWorker.perform_async(quoted_status.account_id, quote.id, 'Quote', 'quote')
    end

    json = Oj.dump(serialize_payload(quote, ActivityPub::AcceptQuoteRequestSerializer, activity_uri: @json['id']))
    ActivityPub::DeliveryWorker.perform_async(json, quoted_status.account_id, @account.inbox_url)
  end

  # Mastodon 5.0 inlines the quoting post in the request, which it sends
  # along with its `Create`: when both are processed at once, saving the
  # post a second time fails on its URI, which would otherwise drop the
  # request silently. Look the post up again instead, the raise below
  # retrying the request if it is still missing.
  def fetch_instrument(quoted_status)
    import_instrument(quoted_status) || ActivityPub::FetchRemoteStatusService.new.call(instrument_uri, on_behalf_of: quoted_status.account, request_id: @options[:request_id])
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    status_from_uri(instrument_uri)
  end

  def import_instrument(quoted_status)
    return unless @json['instrument'].is_a?(Hash)

    # NOTE: Replacing the object's context by that of the parent activity is
    # not sound, but it's consistent with the rest of the codebase
    instrument = @json['instrument'].merge({ '@context' => @json['@context'] })
    return if non_matching_uri_hosts?(@account.uri, instrument['id'])

    ActivityPub::FetchRemoteStatusService.new.call(instrument['id'], prefetched_body: instrument, on_behalf_of: quoted_status.account, request_id: @options[:request_id])
  end

  def reject_quote_request!(quoted_status, quote = nil)
    # Unlike upstream, mark the copy of the quoting post we may already have
    # as rejected, so that it does not stay pending here
    update_quote!(quote) { quote.reject! } if quote&.pending?

    quote ||= Quote.new(
      quoted_status: quoted_status,
      quoted_account: quoted_status.account,
      status: Status.new(account: @account, uri: instrument_uri),
      account: @account
    )

    json = Oj.dump(serialize_payload(quote, ActivityPub::RejectQuoteRequestSerializer, activity_uri: @json['id']))
    ActivityPub::DeliveryWorker.perform_async(json, quoted_status.account_id, @account.inbox_url)
  end

  # Records the id of the request along with the change of the quote, unless
  # the server reused the id of the request of another quote, which would
  # violate the uniqueness of the ids of requests
  def update_quote!(quote)
    quote.activity_uri = @json['id'] unless Quote.where(activity_uri: @json['id']).where.not(id: quote.id).exists?
    yield
  rescue ActiveRecord::RecordNotUnique
    quote.restore_attributes(%w(activity_uri))
    yield
  end

  # Mastodon 5.0 sends the request along with the `Create` of the quoting
  # post, which may have been saved before its quote is linked to the quoted
  # post. Raise so that the request is retried once it is, instead of
  # dropping it and leaving the quote pending on the other server. Quotes of
  # other posts, or posts of others, are still ignored.
  #
  # Only recent posts are waited for, so that bogus requests about older
  # posts are ignored instead of being retried until they give up.
  def ensure_quote_linked!(status)
    return if status.nil? || status.account_id != @account.id || status.created_at < RECENT_INSTRUMENT_DELAY.ago
    return if status.quote.present? && (status.quote.quoted_status_id.present? || status.quote.deleted?)

    raise Mastodon::RaceConditionError, "Quote of #{instrument_uri} is not linked to the quoted post yet"
  end

  def matching_quote?(status, quoted_status)
    status.present? && status.account_id == @account.id && status.quote.present? && status.quote.quoted_status_id == quoted_status.id
  end

  def instrument_uri
    value_or_id(@json['instrument'])
  end
end
