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
    if @quote.quoted_status.distributable? && @quote.status.distributable? && public_fetch_mode?
      expires_in 30.seconds, public: true
    else
      response.headers['Vary'] = 'Signature'
    end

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

    # Unlike upstream, only reveal the URI of a quoting post which is not
    # public or unlisted to signed requests: the servers that verify the
    # quote, which may be any server with followers of its author, sign
    # their fetches. Quote ids are not guessable either.
    not_found unless @quote.status.distributable? || signed_request_account.present?
  rescue ActiveRecord::RecordNotFound, Mastodon::NotPermittedError
    not_found
  end
end
