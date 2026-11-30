# frozen_string_literal: true

class ActivityPub::RefetchAndVerifyQuoteWorker
  include Sidekiq::Worker
  include ExponentialBackoff
  include JsonLdHelper

  sidekiq_options queue: 'pull', retry: 5

  def perform(quote_id, quoted_uri, options = {})
    quote = Quote.find(quote_id)

    # The quoting post may have been soft-deleted since, leaving nothing to show
    return true if quote.status.nil?

    ActivityPub::VerifyQuoteService.new.call(quote, options['approval_uri'], fetchable_quoted_uri: quoted_uri, request_id: options['request_id'])
    ::DistributionWorker.perform_async(quote.status_id, { 'update' => true, 'skip_notifications' => true }) if quote.state_previously_changed?
  rescue ActiveRecord::RecordNotFound
    # Do nothing
    true
  rescue Mastodon::UnexpectedResponseError => e
    raise e unless response_error_unsalvageable?(e.response)
  rescue *ActivityPub::VerifyQuoteService::PERMANENT_ERRORS
    # Retrying would not help
    true
  end
end
