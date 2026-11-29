# frozen_string_literal: true

# Serves the `FeatureAuthorization` (FEP-7aa9) a local account gave to be
# featured in a remote collection, which servers check before showing the
# account in the collection
class ActivityPub::FeatureAuthorizationsController < ActivityPub::BaseController
  include SignatureVerification
  include Authorization
  include AccountOwnedConcern

  before_action :require_signature!, if: :authorized_fetch_mode?
  before_action :set_collection_item
  before_action :set_cache_headers

  def show
    if public_fetch_mode?
      expires_in 30.seconds, public: true
    else
      response.headers['Vary'] = 'Signature'
    end

    render json: @collection_item, serializer: ActivityPub::FeatureAuthorizationSerializer, adapter: ActivityPub::Adapter, content_type: 'application/activity+json'
  end

  private

  def pundit_user
    signed_request_account
  end

  def set_collection_item
    @collection_item = @account.collection_items.accepted.find(params[:id])

    authorize @collection_item.collection, :show?
  rescue ActiveRecord::RecordNotFound, Mastodon::NotPermittedError
    not_found
  end
end
