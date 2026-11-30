# frozen_string_literal: true

class ActivityPub::Activity::Add < ActivityPub::Activity
  def perform
    target_uri = value_or_id(@json['target'])
    # A target without an id would otherwise match missing collection URIs
    return if target_uri.blank?

    case target_uri
    when @account.featured_collection_url
      add_featured
    when @account.collections_url.presence
      add_collection
    else
      @collection = @account.collections.find_by(uri: target_uri)
      add_collection_item if @collection
    end
  end

  private

  def add_featured
    # Mastodon 4.0 and later also add featured hashtags to this collection,
    # which this version does not support
    return if @object.is_a?(Hash) && @object['type'] == 'Hashtag'

    status = status_from_object

    return unless !status.nil? && status.account_id == @account.id && !@account.pinned?(status)

    StatusPin.create!(account: @account, status: status)
  end

  # A collection (FEP-7aa9) the account features
  def add_collection
    if @object.is_a?(Hash)
      ActivityPub::ProcessFeaturedCollectionService.new.call(@account, @object, request_id: @options[:request_id])
    elsif !non_matching_uri_hosts?(@account.uri, object_uri)
      # Collections are served by the server of their author, so do not let
      # it make this server fetch documents from others
      ActivityPub::FetchRemoteFeaturedCollectionService.new.call(object_uri, request_id: @options[:request_id])
    end
  end

  # An account featured in one of the collections of the account
  def add_collection_item
    ActivityPub::ProcessFeaturedItemService.new.call(@collection, @object, request_id: @options[:request_id])
  end
end
