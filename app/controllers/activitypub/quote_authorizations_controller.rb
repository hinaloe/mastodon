# frozen_string_literal: true

# Serves the `QuoteAuthorization` (FEP-044f) given for an accepted quote of a
# local post, which servers check before showing the quote
class ActivityPub::QuoteAuthorizationsController < ActivityPub::BaseController
  include SignatureVerification
  include Authorization
  include AccountOwnedConcern

  before_action :require_signature!, if: :authorized_fetch_mode?
  before_action :set_quote_authorization
  before_action :set_cache_headers

  def show
    expires_in 30.seconds, public: true if @quote.quoted_status.distributable? && public_fetch_mode?
    render json: @quote, serializer: ActivityPub::QuoteAuthorizationSerializer, adapter: ActivityPub::Adapter, content_type: 'application/activity+json'
  end

  private

  def pundit_user
    signed_request_account
  end

  def set_quote_authorization
    @quote = Quote.accepted.where(quoted_account: @account).find(params[:id])
    return not_found unless @quote.status.present? && @quote.quoted_status.present?

    # Check access to the quoted post, not the quoting one, which can be
    # a followers-only post of someone else
    authorize @quote.quoted_status, :show?
  rescue ActiveRecord::RecordNotFound, Mastodon::NotPermittedError
    not_found
  end
end
