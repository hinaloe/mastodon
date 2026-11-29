# frozen_string_literal: true

# Forgets rejected and revoked collection items (FEP-7aa9) after a while, as
# upstream does, so that an inclusion refused or revoked once can be
# requested again later
class Scheduler::CollectionItemCleanupScheduler
  include Sidekiq::Worker

  RETENTION_PERIOD = 24.hours

  sidekiq_options retry: 0

  def perform
    CollectionItem
      .where(state: [:rejected, :revoked])
      .where(updated_at: ...(RETENTION_PERIOD.ago))
      .destroy_all
  end
end
