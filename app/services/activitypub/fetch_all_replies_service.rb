# frozen_string_literal: true

# Fetches the replies of one post from its replies collection, following its
# pages, for ActivityPub::FetchAllRepliesWorker. Collection pages are only
# read from the server of the post; replies may be on any server, and each is
# checked against its own origin when fetched.
class ActivityPub::FetchAllRepliesService < BaseService
  include JsonLdHelper

  # Max number of replies to fetch for a single post
  MAX_REPLIES = 500

  # @param status_uri [String]
  # @param collection_or_uri [String, Hash] The replies collection of the post
  # @param max_pages [Integer]
  # @return [Array(Array<String>, Integer), nil] The URIs queued for fetching and the number of pages read
  def call(status_uri, collection_or_uri, max_pages: 1, request_id: nil)
    @status_uri = status_uri

    items, n_pages = collection_items(collection_or_uri, max_pages: max_pages)
    return if items.nil?

    uris = filter_replies(items)

    FetchReplyWorker.push_bulk(uris) { |reply_uri| [reply_uri, { 'request_id' => request_id }] }

    [uris, n_pages]
  end

  private

  def collection_items(collection_or_uri, max_pages:)
    collection = fetch_collection_page(collection_or_uri)
    return unless collection.is_a?(Hash)

    collection = fetch_collection_page(collection['first']) if collection['first'].present?
    return unless collection.is_a?(Hash)

    items   = []
    n_pages = 1

    while collection.is_a?(Hash)
      items.concat(as_array(collection_page_items(collection)))

      break if items.size >= MAX_REPLIES || n_pages >= max_pages

      break if collection['next'].blank?

      collection = fetch_collection_page(collection['next'])
      n_pages += 1
    end

    [items, n_pages]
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
    return if collection_or_uri.blank? || different_host?(collection_or_uri)

    # Do not follow redirects, which could lead to another server. A page
    # that cannot be fetched is skipped rather than stopping the whole walk.
    fetch_resource_without_id_validation(collection_or_uri, nil, false, allow_redirects: false)
  end

  def filter_replies(items)
    uris = items.map { |item| value_or_id(item) }.grep(String).reject { |uri| blocked_domain?(uri) }

    # Also refresh the known replies we do not get updates for
    parent_id = Status.where(uri: @status_uri).pick(:id)
    uris.concat(Status.where.not(uri: uris).where(in_reply_to_id: parent_id).unsubscribed.pluck(:uri).uniq) unless parent_id.nil?

    # Do not fetch replies that are local, new, or recently checked
    dont_update = Status.where(uri: uris).should_not_fetch_replies.pluck(:uri)

    # Mark the replies we are about to refresh. Only touch posts we already
    # know as replies to this one, so that a collection cannot delay the
    # fetching of unrelated posts.
    # Use update_all rather than touch, which would also change updated_at.
    Status.where(uri: uris, in_reply_to_id: parent_id).should_fetch_replies.update_all(fetched_replies_at: Time.now.utc) unless parent_id.nil?

    (uris.uniq - dont_update).take(MAX_REPLIES)
  end

  def blocked_domain?(uri)
    DomainBlock.suspend?(Addressable::URI.parse(uri).normalized_host)
  rescue Addressable::URI::InvalidURIError
    true
  end

  def different_host?(uri)
    Addressable::URI.parse(uri).normalized_host != Addressable::URI.parse(@status_uri).normalized_host
  rescue Addressable::URI::InvalidURIError
    true
  end
end
