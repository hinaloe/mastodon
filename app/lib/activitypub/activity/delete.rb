# frozen_string_literal: true

class ActivityPub::Activity::Delete < ActivityPub::Activity
  def perform
    if @account.uri == object_uri
      delete_person
    else
      delete_note
    end
  end

  private

  def delete_person
    with_lock("delete_in_progress:#{@account.id}", autorelease: 2.hours, raise_on_failure: false) do
      DeleteAccountService.new.call(@account, reserve_username: false, skip_activitypub: true)
    end
  end

  def delete_note
    return if object_uri.nil?

    with_lock("delete_status_in_progress:#{object_uri}", raise_on_failure: false) do
      unless invalid_origin?(object_uri)
        # This lock ensures a concurrent `ActivityPub::Activity::Create` either
        # does not create a status at all, or has finished saving it to the
        # database before we try to load it.
        # Without the lock, `delete_later!` could be called after `delete_arrived_first?`
        # and `Status.find` before `Status.create!`
        with_lock("create:#{object_uri}") { delete_later!(object_uri) }

        Tombstone.find_or_create_by(uri: object_uri, account: @account)
      end

      case object_type
      when 'QuoteAuthorization'
        revoke_quote
      when 'FeatureAuthorization'
        revoke_feature_authorization
      when 'Note', 'Question'
        delete_status
      else
        delete_status || revoke_quote || revoke_feature_authorization
      end
    end
  end

  def object_type
    @object['type'] if @object.is_a?(Hash)
  end

  def delete_status
    @status   = Status.find_by(uri: object_uri, account: @account)
    @status ||= Status.find_by(uri: @object['atomUri'], account: @account) if @object.is_a?(Hash) && @object['atomUri'].present?

    return if @status.nil?

    forwarder = ActivityPub::Forwarder.new(@account, @json, @status)
    forwarder.forward! if forwarder.forwardable?
    delete_now!

    true
  end

  # Deleting a `QuoteAuthorization` revokes the approval of a quote. Only the
  # quoted account can do so, which the lookup ensures.
  def revoke_quote
    @quote = Quote.find_by(approval_uri: object_uri, quoted_account: @account, state: [:pending, :accepted])
    return if @quote.nil?

    # The quoting post may have been soft-deleted, which hides it from the
    # default scope, but the quote must still be revoked in case it is restored
    quoting_status = @quote.status || Status.with_discarded.find_by(id: @quote.status_id)
    return if quoting_status.nil?

    @quote.status = quoting_status

    unless quoting_status.discarded?
      forwarder = ActivityPub::Forwarder.new(@account, @json, quoting_status)
      forwarder.forward! if forwarder.forwardable?
    end

    @quote.reject!

    DistributionWorker.perform_async(@quote.status_id, { 'update' => true, 'skip_notifications' => true }) unless quoting_status.discarded?
  end

  # Deleting a `FeatureAuthorization` (FEP-7aa9) revokes the consent of a
  # remote account to be featured in a remote collection. Only the featured
  # account can do so, which the lookup ensures. Unlike upstream, which only
  # handles this for local collections, the item is refused here, so that it
  # is no longer shown until a new authorization is verified.
  def revoke_feature_authorization
    return if non_matching_uri_hosts?(@account.uri, object_uri)

    collection_item = CollectionItem.where.not(state: :rejected).find_by(approval_uri: object_uri, account_id: @account.id)
    return if collection_item.nil?

    collection_item.update!(state: :rejected, approval_last_verified_at: nil)

    true
  end

  def delete_now!
    RemoveStatusService.new.call(@status, redraft: false)
  end
end
