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

  def distribute_stamp_deletion!
    ActivityPub::DeliveryWorker.push_bulk(inboxes) do |inbox_url|
      [signed_activity_json, @account.id, inbox_url]
    end
  end

  # Unlike upstream, which also delivers through the reach of the collection
  # on behalf of its author, only deliver as the featured account, to the
  # author of the collection and to the other accounts it features
  def inboxes
    inboxes = @collection.accounts.where.not(domain: nil).inboxes
    inboxes.unshift(@collection.account.inbox_url) if @collection.account.inbox_url.present?
    inboxes.uniq
  end

  def signed_activity_json
    @signed_activity_json ||= Oj.dump(serialize_payload(@collection_item, ActivityPub::DeleteFeatureAuthorizationSerializer, signer: @account, always_sign: true))
  end
end
