# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Scheduler::CollectionItemCleanupScheduler do
  subject { described_class.new }

  let!(:accepted_item) { Fabricate(:collection_item, state: :accepted, updated_at: 2.days.ago) }
  let!(:old_revoked_item) { Fabricate(:collection_item, state: :revoked, updated_at: 2.days.ago) }
  let!(:old_rejected_item) { Fabricate(:unverified_remote_collection_item, state: :rejected, updated_at: 2.days.ago) }
  let!(:recent_revoked_item) { Fabricate(:collection_item, state: :revoked, updated_at: 1.hour.ago) }

  it 'runs one job at a time' do
    expect(described_class.sidekiq_options).to include('lock' => :until_executed)
  end

  it 'removes old rejected items, but keeps revoked ones' do
    subject.perform

    expect(CollectionItem.where(id: [accepted_item.id, old_revoked_item.id, old_rejected_item.id, recent_revoked_item.id]).pluck(:id))
      .to contain_exactly(accepted_item.id, old_revoked_item.id, recent_revoked_item.id)
  end
end
