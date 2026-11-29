# frozen_string_literal: true

# Fetches the collections a remote account features (`featuredCollections`,
# FEP-7aa9)
class ActivityPub::FetchFeaturedCollectionsCollectionService < BaseService
  include JsonLdHelper

  MAX_PAGES = 10
  MAX_ITEMS = 50

  def call(account, request_id: nil)
    return if account.collections_url.blank? || account.suspended? || account.local?

    @request_id = request_id
    @account = account
    process_items(collection_items(@account.collections_url))
  end

  private

  def collection_items(collection_or_uri)
    collection = fetch_collection_page(collection_or_uri)
    return unless collection.is_a?(Hash)

    collection = fetch_collection_page(collection['first']) if collection['first'].present?

    items = []
    n_pages = 1

    while collection.is_a?(Hash)
      items.concat(as_array(collection_page_items(collection)))

      break if items.size >= MAX_ITEMS || n_pages >= MAX_PAGES

      collection = collection['next'].present? ? fetch_collection_page(collection['next']) : nil
      n_pages += 1
    end

    items
  end

  def collection_page_items(collection)
    case collection['type']
    when 'Collection', 'CollectionPage'
      collection['items']
    when 'OrderedCollection', 'OrderedCollectionPage'
      collection['orderedItems']
    end
  end

  def fetch_collection_page(collection_or_uri)
    return collection_or_uri if collection_or_uri.is_a?(Hash)
    return if !collection_or_uri.is_a?(String) || non_matching_uri_hosts?(@account.uri, collection_or_uri)

    fetch_resource_without_id_validation(collection_or_uri, nil, true)
  end

  def process_items(items)
    return if items.nil?

    items.take(MAX_ITEMS).each do |collection_json|
      if collection_json.is_a?(String)
        ActivityPub::FetchRemoteFeaturedCollectionService.new.call(collection_json, request_id: @request_id)
      else
        ActivityPub::ProcessFeaturedCollectionService.new.call(@account, collection_json, request_id: @request_id)
      end
    end
  end
end
