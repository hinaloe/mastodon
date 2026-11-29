# frozen_string_literal: true

class ActivityPub::Activity::Remove < ActivityPub::Activity
  def perform
    target_uri = value_or_id(@json['target'])
    # A target without an id would otherwise match missing collection URIs
    return if target_uri.blank?

    case target_uri
    when @account.featured_collection_url
      remove_featured
    when @account.collections_url.presence
      remove_collection
    else
      @collection = @account.collections.find_by(uri: target_uri)
      remove_collection_item if @collection
    end
  end

  private

  def remove_featured
    status = status_from_uri(object_uri)

    return unless !status.nil? && status.account_id == @account.id

    pin = StatusPin.find_by(account: @account, status: status)
    pin&.destroy!
  end

  # A collection (FEP-7aa9) the account no longer features
  def remove_collection
    collection = @account.collections.find_by(uri: object_uri)

    collection&.destroy!
  end

  # An account removed from one of the collections of the account
  def remove_collection_item
    collection_item = @collection.collection_items.find_by(uri: object_uri)

    collection_item&.destroy!
  end
end
