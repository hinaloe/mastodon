# frozen_string_literal: true

# Revokes the consent a local account gave to be featured in a remote
# collection (FEP-7aa9), and tells the servers who may show it by deleting its
# `FeatureAuthorization`
class RevokeCollectionItemService < BaseService
  include Payloadable

  def call(collection_item)
    @collection_item = collection_item
    @account = collection_item.account
    @collection = @collection_item.collection

    @collection_item.revoke!

    distribute_stamp_deletion!
  end

  private

  # Unlike upstream, which also delivers through the reach of the collection
  # on behalf of its author, only tell the author of the collection, as the
  # featured account: Mastodon only handles this `Delete` for its own
  # collections, and then tells others by removing the item
  def distribute_stamp_deletion!
    return if @collection.account.inbox_url.blank?

    ActivityPub::DeliveryWorker.perform_async(signed_activity_json, @account.id, @collection.account.inbox_url)
  end

  def signed_activity_json
    @signed_activity_json ||= Oj.dump(serialize_payload(@collection_item, ActivityPub::DeleteFeatureAuthorizationSerializer, signer: @account, always_sign: true))
  end
end
