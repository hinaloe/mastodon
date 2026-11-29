# frozen_string_literal: true

# A request to quote a local post (FEP-044f). Quotes allowed by the policy of
# the post are approved automatically with an `Accept` carrying a
# `QuoteAuthorization`; others are refused with a `Reject`.
class ActivityPub::Activity::QuoteRequest < ActivityPub::Activity
  include Payloadable

  def perform
    return if non_matching_uri_hosts?(@account.uri, @json['id']) || instrument_uri.blank?

    quoted_status = status_from_uri(object_uri)
    return if quoted_status.nil? || !quoted_status.account.local? || !quoted_status.distributable? || quoted_status.reblog?

    # A quote the author revoked stays revoked, even if requested again
    if Status.find_by(uri: instrument_uri)&.quote&.revoked?
      reject_quote_request!(quoted_status)
    elsif StatusPolicy.new(@account, quoted_status).quote?
      accept_quote_request!(quoted_status)
    else
      reject_quote_request!(quoted_status)
    end
  end

  private

  def accept_quote_request!(quoted_status)
    # The quoting post may have arrived before the request, be inlined in it,
    # or still need to be fetched
    status = status_from_uri(instrument_uri)
    status ||= import_instrument(quoted_status)
    status ||= ActivityPub::FetchRemoteStatusService.new.call(instrument_uri, on_behalf_of: quoted_status.account, request_id: @options[:request_id])

    # Sanity check
    return unless matching_quote?(status, quoted_status)

    status.quote.ensure_quoted_access
    status.quote.update!(activity_uri: @json['id'])
    status.quote.accept!

    json = Oj.dump(serialize_payload(status.quote, ActivityPub::AcceptQuoteRequestSerializer))
    ActivityPub::DeliveryWorker.perform_async(json, quoted_status.account_id, @account.inbox_url)

    # Ensure local followers get to see the post updated with approval
    DistributionWorker.perform_async(status.id, { 'update' => true, 'skip_notifications' => true })
  end

  def import_instrument(quoted_status)
    return unless @json['instrument'].is_a?(Hash)

    # NOTE: Replacing the object's context by that of the parent activity is
    # not sound, but it's consistent with the rest of the codebase
    instrument = @json['instrument'].merge({ '@context' => @json['@context'] })
    return if non_matching_uri_hosts?(@account.uri, instrument['id'])

    ActivityPub::FetchRemoteStatusService.new.call(instrument['id'], prefetched_body: instrument, on_behalf_of: quoted_status.account, request_id: @options[:request_id])
  end

  def reject_quote_request!(quoted_status)
    # Unlike upstream, mark the copy of the quoting post we may already have
    # as rejected, so that it does not stay pending here
    status = status_from_uri(instrument_uri)

    if matching_quote?(status, quoted_status) && status.quote.pending?
      quote = status.quote
      quote.update!(activity_uri: @json['id'])
      quote.reject!
    else
      quote = Quote.new(
        quoted_status: quoted_status,
        quoted_account: quoted_status.account,
        status: Status.new(account: @account, uri: instrument_uri),
        account: @account,
        activity_uri: @json['id']
      )
    end

    json = Oj.dump(serialize_payload(quote, ActivityPub::RejectQuoteRequestSerializer))
    ActivityPub::DeliveryWorker.perform_async(json, quoted_status.account_id, @account.inbox_url)
  end

  def matching_quote?(status, quoted_status)
    status.present? && status.account_id == @account.id && status.quote.present? && status.quote.quoted_status_id == quoted_status.id
  end

  def instrument_uri
    value_or_id(@json['instrument'])
  end
end
