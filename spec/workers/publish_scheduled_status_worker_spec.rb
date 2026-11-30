# frozen_string_literal: true

require 'rails_helper'

describe PublishScheduledStatusWorker do
  subject { described_class.new }

  let(:scheduled_status) { Fabricate(:scheduled_status, params: { text: 'Hello world, future!' }) }

  describe 'perform' do
    before do
      subject.perform(scheduled_status.id)
    end

    it 'creates a status' do
      expect(scheduled_status.account.statuses.first.text).to eq 'Hello world, future!'
    end

    it 'removes the scheduled status' do
      expect(ScheduledStatus.find_by(id: scheduled_status.id)).to be_nil
    end
  end

  context 'with a quote' do
    let(:quoted_status) { Fabricate(:status, quote_approval_policy: InteractionPolicy::POLICY_FLAGS[:public] << 16) }
    let(:scheduled_status) { Fabricate(:scheduled_status, params: { text: 'Hello world, future!', quoted_status_id: quoted_status.id }) }

    it 'creates a status quoting the post' do
      subject.perform(scheduled_status.id)

      expect(scheduled_status.account.statuses.first.quote).to have_attributes(quoted_status: quoted_status, state: 'accepted')
    end
  end

  context 'with a quote of a post which has been deleted since' do
    let(:scheduled_status) { Fabricate(:scheduled_status, params: { text: 'Hello world, future!', quoted_status_id: -1 }) }

    it 'publishes the post without the quote' do
      subject.perform(scheduled_status.id)

      status = scheduled_status.account.statuses.first
      expect(status.text).to eq 'Hello world, future!'
      expect(status.quote).to be_nil
    end
  end
end
