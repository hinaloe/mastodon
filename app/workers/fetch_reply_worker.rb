# frozen_string_literal: true

class FetchReplyWorker
  include Sidekiq::Worker
  include ExponentialBackoff

  sidekiq_options queue: 'pull', retry: 3

  def perform(child_url, options = {})
    # Only symbolize the option names: a prefetched body must keep its keys
    FetchRemoteStatusService.new.call(child_url, **options.symbolize_keys)
  end
end
