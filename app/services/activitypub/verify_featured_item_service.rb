# frozen_string_literal: true

# Verifies that a remote account authorized a remote collection to feature it
# (FEP-7aa9), by fetching the `FeatureAuthorization` from its server
class ActivityPub::VerifyFeaturedItemService
  include JsonLdHelper

  def call(collection_item, approval_uri, request_id: nil)
    @collection_item = collection_item
    @authorization = fetch_authorization(approval_uri)

    if @authorization.nil?
      @collection_item.update!(state: :rejected)
      return
    end

    @collection_uri = value_or_id(@authorization['interactingObject'])
    @actor_uri = value_or_id(@authorization['interactionTarget'])

    # The authorization must be given by the featured account, for this
    # collection (GHSA-vg36-gxjg-2v46)
    return if non_matching_uri_hosts?(approval_uri, @actor_uri)
    return unless matching_type? && matching_collection_uri? && matching_actors?

    account = Account.remote.find_by(uri: @collection_item.object_uri)
    account ||= ActivityPub::FetchRemoteAccountService.new.call(@collection_item.object_uri, request_id:)
    return if account.blank? || account.local?

    @collection_item.update!(account:, approval_uri:, state: :accepted, approval_last_verified_at: Time.now.utc)
  end

  private

  # Raise on temporary errors so that verification is retried later, and do
  # not follow redirects, as the document must be served from the URI it
  # claims
  def fetch_authorization(uri)
    json = fetch_resource_without_id_validation(uri, nil, true, allow_redirects: false)
    json if json.is_a?(Hash) && json['id'] == uri
  rescue Mastodon::UnexpectedResponseError => e
    # Redirects are never followed, so retrying would not help
    raise unless e.response.respond_to?(:code) && (300...400).cover?(e.response.code)

    nil
  end

  def matching_type?
    supported_context?(@authorization) && equals_or_includes?(@authorization['type'], 'FeatureAuthorization')
  end

  def matching_collection_uri?
    @collection_item.collection.uri == @collection_uri
  end

  def matching_actors?
    @collection_item.object_uri == @actor_uri
  end
end
