# frozen_string_literal: true

# Forgets rejected collection items (FEP-7aa9) after a while, so that an
# inclusion refused once can be requested again later. Unlike upstream,
# revoked items are kept, so that an inclusion the user revoked is not
# accepted again by a new request.
class Scheduler::CollectionItemCleanupScheduler
  include Sidekiq::Worker

  RETENTION_PERIOD = 24.hours

  sidekiq_options retry: 0, lock: :until_executed, lock_ttl: 1.day.to_i

  def perform
    CollectionItem
      .where(state: :rejected)
      .where(updated_at: ...(RETENTION_PERIOD.ago))
      .destroy_all
  end
end
