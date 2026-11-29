# frozen_string_literal: true

class ActivityPub::VerifyQuoteService < BaseService
  include JsonLdHelper

  MAX_SYNCHRONOUS_DEPTH = 2

  # Errors which are worth retrying later
  TEMPORARY_ERRORS = [
    Mastodon::RecursionLimitExceededError,
    Mastodon::RaceConditionError,
    Mastodon::UnexpectedResponseError,
    HTTP::Error,
    OpenSSL::SSL::SSLError,
  ].freeze

  # Errors which mean that the URI cannot be fetched at all
  PERMANENT_ERRORS = [
    Mastodon::ValidationError,
    Addressable::URI::InvalidURIError,
  ].freeze

  # Optionally fetch the quoted post, and verify the quote is authorized
  #
  # The approval URI is only stored on the quote once it has been verified,
  # so that a post cannot claim the authorization given to another post.
  #
  # Unlike upstream, the quoted post is always fetched from its URI rather
  # than imported from an object inlined in the quote post or in the
  # authorization.
  #
  # @param quote [Quote]
  # @param approval_uri [String, nil] URI of the claimed `QuoteAuthorization`
  # @param fetchable_quoted_uri [String, nil] URI of the quoted post
  # @param prefetched_approval [String, nil] Body of the `QuoteAuthorization`
  # @param request_id [String, nil]
  # @param depth [Integer, nil] Number of posts fetched synchronously so far
  # @param keep_pending [Boolean] Do not reject the quote when the
  #   authorization cannot be fetched, e.g. for the `Accept` of a request,
  #   which a later `Accept` may still prove
  def call(quote, approval_uri, fetchable_quoted_uri: nil, prefetched_approval: nil, request_id: nil, depth: nil, keep_pending: false)
    @request_id = request_id
    @keep_pending = keep_pending
    @depth = depth || 0
    @quote = quote
    @approval_uri = approval_uri.presence || @quote.approval_uri
    @fetching_error = nil

    fetch_quoted_post_if_needed!(fetchable_quoted_uri)
    return if quote.quoted_account&.local?
    return if fast_track_approval!

    if @approval_uri.blank?
      # Quotes without authorization (e.g. self-quotes, or Misskey-style
      # quotes) still need the quoted post, so retry if it could not be fetched
      raise @fetching_error if @quote.quoted_status.nil? && @fetching_error

      return
    end

    @json = fetch_approval_object(@approval_uri, prefetched_body: prefetched_approval)
    if @json.nil?
      quote.reject! unless @keep_pending
      return
    end

    @attributed_to = string_uri(first_of_value(@json['attributedTo']))
    return if @attributed_to.nil? || non_matching_uri_hosts?(@approval_uri, @attributed_to)
    return unless matching_type? && matching_quote_uri?

    # Raise an error if we failed to fetch the quoted post, so that it can be
    # retried later
    raise @fetching_error if @quote.quoted_status.nil? && @fetching_error

    return unless matching_quoted_post? && matching_quoted_author?

    quote.accept!(approval_uri: @approval_uri)
  end

  private

  # FEP-044f defines rules that don't require the approval flow
  def fast_track_approval!
    return false if @quote.quoted_status_id.blank?

    # Always allow someone to quote themselves
    if @quote.account_id == @quote.quoted_account_id
      @quote.accept!

      return true
    end

    false
  end

  def fetch_approval_object(uri, prefetched_body: nil)
    json = prefetched_body.nil? ? fetch_approval_document(uri) : body_to_json(prefetched_body)
    json if json.is_a?(Hash) && json['id'] == uri
  end

  # Raise on temporary errors so that verification is retried later instead
  # of rejecting the quote, and do not follow redirects, as the document must
  # be served from the URI it claims
  def fetch_approval_document(uri)
    fetch_resource_without_id_validation(uri, signing_account, true, allow_redirects: false)
  rescue Mastodon::UnexpectedResponseError => e
    # Redirects are never followed, so retrying would not help
    raise unless redirect_response?(e.response)

    nil
  end

  # The authorization of a quote may only be served to those who can see the
  # quoting post, which its author always can
  def signing_account
    @quote.account.local? ? @quote.account : @quote.account.followers.local.first
  end

  def redirect_response?(response)
    response.respond_to?(:code) && (300...400).cover?(response.code)
  end

  def matching_type?
    supported_context?(@json) && equals_or_includes?(@json['type'], 'QuoteAuthorization')
  end

  def matching_quote_uri?
    ActivityPub::TagManager.instance.uri_for(@quote.status) == string_uri(@json['interactingObject'])
  end

  def fetch_quoted_post_if_needed!(uri)
    return if !uri.is_a?(String) || unsupported_uri_scheme?(uri) || @quote.quoted_status.present?

    status = ActivityPub::TagManager.instance.uri_to_resource(uri, Status)
    raise Mastodon::RecursionLimitExceededError if @depth > MAX_SYNCHRONOUS_DEPTH && status.nil?

    status ||= ActivityPub::FetchRemoteStatusService.new.call(uri, on_behalf_of: @quote.account.followers.local.first, request_id: @request_id, depth: @depth + 1, raise_on_temporary_error: true)

    return if status.nil? || status.reblog?

    # Do not keep an invalid quoted post (e.g. a private post of someone
    # else) around in memory
    @quote.reload unless @quote.update(quoted_status: status)
  rescue Mastodon::UnexpectedResponseError => e
    # Redirects are never followed for posts, so retrying would not help
    if redirect_response?(e.response)
      Rails.logger.debug { "Error fetching quoted post #{uri}: #{e}" }
    else
      @fetching_error = e
    end
  rescue *TEMPORARY_ERRORS => e
    @fetching_error = e
  rescue *PERMANENT_ERRORS => e
    Rails.logger.debug { "Error fetching quoted post #{uri}: #{e}" }
  end

  def matching_quoted_post?
    return false if @quote.quoted_status_id.blank?

    ActivityPub::TagManager.instance.uri_for(@quote.quoted_status) == string_uri(@json['interactionTarget'])
  end

  # Like `value_or_id`, but ignoring anything else than a string
  def string_uri(value)
    value = value['id'] if value.is_a?(Hash)
    value if value.is_a?(String)
  end

  def matching_quoted_author?
    ActivityPub::TagManager.instance.uri_for(@quote.quoted_account) == @attributed_to
  end
end
