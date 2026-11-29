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

    return if @quote.status.distributable?

    # Unlike upstream, only reveal the URI of a quoting post which is not
    # public or unlisted to signed requests. Any server with followers of its
    # author verifies the quote, and this server cannot know which ones do,
    # since it does not know who follows a remote account elsewhere, so any
    # signer is accepted; quote ids are not guessable. Ask for a signature
    # rather than answering 404, which verifiers take as a permanent refusal
    # of the quote, whereas they retry 401.
    render plain: signature_verification_failure_reason.presence || 'Request not signed', status: 401 if signed_request_account.nil?
  rescue ActiveRecord::RecordNotFound, Mastodon::NotPermittedError
    not_found
  end
end
