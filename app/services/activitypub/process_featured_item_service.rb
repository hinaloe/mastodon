# frozen_string_literal: true

# Stores an item of a remote collection (a `FeaturedItem`, FEP-7aa9). Remote
# accounts are only featured once their `FeatureAuthorization` is verified,
# and local accounts only with the consent they gave here.
class ActivityPub::ProcessFeaturedItemService
  include JsonLdHelper
  include Redisable
  include Lockable

  PROCESSING_DELAY = (30.seconds)..(10.minutes)

  def call(collection, uri_or_object, position: nil, request_id: nil)
    @collection = collection
    @request_id = request_id
    @item_json = uri_or_object.is_a?(String) ? fetch_resource(uri_or_object, true) : uri_or_object
    return unless @item_json.is_a?(Hash)

    @actor_uri = value_or_id(@item_json['featuredObject'])
    @approval_uri = value_or_id(@item_json['featureAuthorization'])
    return if @actor_uri.blank? || !@item_json['id'].is_a?(String)
    return if non_matching_uri_hosts?(@collection.uri, @item_json['id'])
    # The authorization must come from the server of the featured account
    # (GHSA-vg36-gxjg-2v46)
    return if non_matching_actor_and_approval_uris?
    return if non_supported_object_type?

    @collection_item = existing_item || pre_approved_item
    # Unlike upstream, local accounts are only featured with the consent they
    # gave here, rather than by fetching their authorization from this server
    @collection_item ||= new_item unless local_actor_uri?
    return if @collection_item.nil?

    with_lock("collection_item:#{@item_json['id']}") do
      @collection_item.position = position unless position.nil?
      @collection_item.update!(
        uri: @item_json['id'],
        object_uri: @actor_uri
      )

      verify_authorization! unless @collection_item.account&.local?

      @collection_item
    end
  end

  private

  def existing_item
    @collection.collection_items.find_by(uri: @item_json['id'])
  end

  def pre_approved_item
    # This is a local account that has authorized this item already
    local_account = ActivityPub::TagManager.instance.uri_to_resource(@actor_uri, Account) if local_actor_uri?
    @collection.collection_items.accepted_partial(local_account).first if local_account.present?
  end

  def new_item
    return if @collection.collection_items.count >= ActivityPub::ProcessFeaturedCollectionService::ITEMS_LIMIT

    @collection.collection_items.new(
      created_at: @item_json['published']
    )
  end

  def local_actor_uri?
    return @local_actor_uri if instance_variable_defined?(:@local_actor_uri)

    @local_actor_uri = ActivityPub::TagManager.instance.local_uri?(@actor_uri)
  end

  def non_matching_actor_and_approval_uris?
    return false if local_actor_uri?

    @approval_uri.blank? || non_matching_uri_hosts?(@actor_uri, @approval_uri)
  end

  def non_supported_object_type?
    return false if local_actor_uri?
    return false if Account.exists?(uri: @actor_uri)

    object_json = fetch_resource(@actor_uri, true, nil, raise_on_temporary_error: true)
    object_json.nil? || !equals_or_includes_any?(object_json['type'], ActivityPub::FetchRemoteAccountService::SUPPORTED_TYPES)
  end

  def verify_authorization!
    ActivityPub::VerifyFeaturedItemService.new.call(@collection_item, @approval_uri, request_id: @request_id)
  rescue Mastodon::RecursionLimitExceededError, Mastodon::UnexpectedResponseError, HTTP::Error, OpenSSL::SSL::SSLError
    ActivityPub::VerifyFeaturedItemWorker.perform_in(rand(PROCESSING_DELAY), @collection_item.id, @approval_uri, @request_id)
  end
end
