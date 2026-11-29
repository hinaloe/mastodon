# frozen_string_literal: true

# A request to feature a local account in a remote collection (FEP-7aa9).
# Requests allowed by the policy of the account are approved automatically
# with an `Accept` carrying a `FeatureAuthorization`; others are refused with
# a `Reject`.
class ActivityPub::Activity::FeatureRequest < ActivityPub::Activity
  include Payloadable
  include Redisable
  include Lockable

  def perform
    return if non_matching_uri_hosts?(@account.uri, @json['id'])

    @featured_account = account_from_uri(object_uri)
    return if @featured_account.nil? || !@featured_account.local? || @featured_account.suspended?

    @collection = find_or_fetch_collection
    return if @collection.nil?

    with_lock("feature_request:#{@collection.id}:#{@featured_account.id}") do
      collection_item = @collection.collection_items.find_by(account: @featured_account)

      if collection_item&.revoked? || CollectionItemRevocation.revoked?(@featured_account, @collection.uri)
        # Unlike upstream, which fails on repeated requests, an inclusion
        # that was revoked stays revoked, even after the author of the
        # collection removed the item or the collection
        # (see `CollectionItemRevocation`)
        reject_request!(collection_item)
      elsif AccountPolicy.new(@account, @featured_account).feature?
        accept_request!(collection_item)
      else
        # Unlike upstream, also revoke an inclusion accepted before the policy
        # started refusing it
        RevokeCollectionItemService.new.call(collection_item) if collection_item&.accepted?
        reject_request!(collection_item)
      end
    end
  end

  private

  def accept_request!(collection_item)
    if collection_item.nil?
      collection_item = @collection.collection_items.create!(account: @featured_account, activity_uri: @json['id'], state: :accepted)
    elsif !collection_item.accepted?
      collection_item.update!(activity_uri: @json['id'], state: :accepted)
    end

    queue_delivery!(collection_item, ActivityPub::AcceptFeatureRequestSerializer)
  end

  def reject_request!(collection_item)
    collection_item ||=CollectionItem.new(collection: @collection, account: @featured_account, state: :rejected)

    queue_delivery!(collection_item, ActivityPub::RejectFeatureRequestSerializer)
  end

  def find_or_fetch_collection
    uri = value_or_id(@json['instrument'])
    return if !uri.is_a?(String) || non_matching_uri_hosts?(@account.uri, uri)

    collection = @account.collections.find_by(uri:)
    return collection if collection.present?

    collection = ActivityPub::FetchRemoteFeaturedCollectionService.new.call(uri, request_id: @options[:request_id])
    return collection if collection.present? && collection.account_id == @account.id

    nil
  end

  def queue_delivery!(collection_item, serializer)
    json = Oj.dump(serialize_payload(collection_item, serializer, activity_uri: @json['id']))
    ActivityPub::DeliveryWorker.perform_async(json, @featured_account.id, @account.inbox_url)
  end
end
