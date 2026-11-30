require 'rails_helper'

describe ActivityPub::StatusUpdateDistributionWorker do
  subject { described_class.new }

  let(:status)   { Fabricate(:status, text: 'foo') }
  let(:follower) { Fabricate(:account, protocol: :activitypub, inbox_url: 'http://example.com') }

  describe '#perform' do
    before do
      follower.follow!(status.account)

      status.snapshot!
      status.text = 'bar'
      status.edited_at = Time.now.utc
      status.snapshot!
      status.save!
    end

    context 'with public status' do
      before do
        status.update(visibility: :public)
      end

      it 'delivers to followers' do
        expect_push_bulk_to_match(ActivityPub::DeliveryWorker, [[kind_of(String), status.account.id, 'http://example.com', anything]])

        subject.perform(status.id)
      end
    end

    context 'with private status' do
      before do
        status.update(visibility: :private)
      end

      it 'delivers to followers' do
        expect_push_bulk_to_match(ActivityPub::DeliveryWorker, [[kind_of(String), status.account.id, 'http://example.com', anything]])

        subject.perform(status.id)
      end
    end
  end

  describe '#perform with the time of a change which is not an edit' do
    let(:updated_at) { Time.utc(2026, 11, 30, 12, 0, 0) }

    before do
      follower.follow!(status.account)
    end

    it 'delivers an update with that time to a never edited post' do
      payloads = []
      allow(ActivityPub::DeliveryWorker).to receive(:push_bulk) do |inboxes, &block|
        payloads.concat(inboxes.map { |inbox| block.call(inbox) })
      end

      subject.perform(status.id, { 'updated_at' => updated_at.iso8601 })

      json = Oj.load(payloads.first.first)
      expect(json).to include(
        'type' => 'Update',
        'id' => "#{ActivityPub::TagManager.instance.uri_for(status)}#updates/#{updated_at.to_i}",
        'published' => updated_at.iso8601
      )
    end
  end
end
