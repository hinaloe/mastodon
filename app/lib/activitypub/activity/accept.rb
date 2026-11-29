# frozen_string_literal: true

class ActivityPub::Activity::Accept < ActivityPub::Activity
  def perform
    return accept_follow_for_relay if relay_follow?
    return accept_follow!(follow_request_from_object) unless follow_request_from_object.nil?
    return accept_quote!(quote_request_from_object) unless quote_request_from_object.nil?

    case @object['type']
    when 'Follow'
      accept_embedded_follow
    end
  end

  private

  def accept_embedded_follow
    target_account = account_from_uri(target_uri)

    return if target_account.nil? || !target_account.local?

    follow_request = FollowRequest.find_by(account: target_account, target_account: @account)
    accept_follow!(follow_request)
  end

  def accept_follow!(request)
    return if request.nil?

    is_first_follow = !request.target_account.followers.local.exists?
    request.authorize!

    RemoteAccountRefreshWorker.perform_async(request.target_account_id) if is_first_follow
  end

  # The `result` of the `Accept` of a `QuoteRequest` is the `QuoteAuthorization`
  # of the quote. Unlike upstream, which trusts the `Accept`, the
  # authorization is fetched and verified before it is stored, as for quotes
  # of remote posts.
  def accept_quote!(quote)
    approval_uri = value_or_id(first_of_value(@json['result']))
    return if !approval_uri.is_a?(String) || unsupported_uri_scheme?(approval_uri) || non_matching_uri_hosts?(approval_uri, @account.uri) || !quote.pending?

    # The quoting post is not loaded when it has been soft-deleted
    status = quote.status
    return if status.nil? || !status.local?

    ActivityPub::VerifyQuoteService.new.call(quote, approval_uri, request_id: @options[:request_id])

    # The authorization could not be verified, e.g. because it does not
    # exist, in which case the quote has been rejected
    return DistributionWorker.perform_async(status.id, { 'update' => true, 'skip_notifications' => true }) if quote.rejected?
    return unless quote.accepted?

    # Show the approved quote to local followers, without notifying boosters,
    # and to remote ones, along with its authorization
    DistributionWorker.perform_async(status.id, { 'update' => true, 'skip_notifications' => true })
    ActivityPub::StatusUpdateDistributionWorker.perform_async(status.id, { 'updated_at' => Time.now.utc.iso8601 })
  end

  def accept_follow_for_relay
    relay.update!(state: :accepted)
  end

  def relay
    @relay ||= Relay.find_by(follow_activity_id: object_uri) unless object_uri.nil?
  end

  def relay_follow?
    relay.present?
  end

  def target_uri
    @target_uri ||= value_or_id(@object['actor'])
  end
end
