# frozen_string_literal: true

# Stores a remote `FeaturedCollection` (FEP-7aa9) and processes its items
class ActivityPub::ProcessFeaturedCollectionService
  include JsonLdHelper
  include Redisable
  include Lockable

  ITEMS_LIMIT = 150
  # The largest value of the `integer` column storing `totalItems`
  MAX_INTEGER = (2**31) - 1

  def call(account, json, request_id: nil)
    @account = account
    @json = json
    @request_id = request_id
    return if !@json.is_a?(Hash) || @account.local? || @account.suspended?
    return if non_matching_uri_hosts?(@account.uri, @json['id'])
    return unless value_or_id(@json['attributedTo']) == @account.uri

    with_lock("collection:#{@json['id']}") do
      Collection.transaction do
        @collection = @account.collections.find_or_initialize_by(uri: @json['id'])

        @collection.update!(collection_attributes)

        @items = as_array(@json['orderedItems'])[0, ITEMS_LIMIT]
        item_uris = @items.filter_map { |i| value_or_id(i) }

        # Unlike upstream, keep the consent given by local accounts before the
        # collection adds them, which have no URI yet, even when there is no
        # item left
        @collection.collection_items.where.not(uri: nil).where.not(uri: item_uris).delete_all
      end

      process_items!

      @collection
    end
  end

  private

  def summary_map
    @json['summaryMap'] if @json['summaryMap'].is_a?(Hash)
  end

  def truncated_summary
    text = summary_map&.values&.first || @json['summary'] || ''
    text = '' unless text.is_a?(String)
    text[0, Collection::DESCRIPTION_LENGTH_HARD_LIMIT]
  end

  def language
    summary_map&.keys&.first
  end

  def url
    url = url_to_href(@json['url'], 'text/html')
    return @json['id'] if url.blank? || unsupported_uri_scheme?(url)

    url
  end

  def tag_name
    @json['topic']['name'] if @json['topic'].is_a?(Hash) && @json['topic']['name'].is_a?(String)
  end

  def collection_attributes
    name = @json['name'].is_a?(String) ? @json['name'] : ''

    {
      local: false,
      name: name[0, Collection::NAME_LENGTH_HARD_LIMIT],
      description_html: truncated_summary,
      language:,
      # Unlike upstream, do not refuse collections missing these flags
      sensitive: @json['sensitive'] == true,
      discoverable: @json['discoverable'] == true,
      original_number_of_items: @json['totalItems'].is_a?(Integer) ? @json['totalItems'].clamp(0, MAX_INTEGER) : 0,
      tag_name:,
      url:,
    }
  end

  def process_items!
    @items.each_with_index do |item_json, index|
      ActivityPub::ProcessFeaturedItemWorker.perform_async(@collection.id, item_json, index + 1, @request_id)
    end
  end
end
