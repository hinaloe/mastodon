require 'rails_helper'

RSpec.describe ActivityPub::Activity::Reject do
  let(:sender)    { Fabricate(:account) }
  let(:recipient) { Fabricate(:account) }
  let(:object_json) do
    {
      id: 'bar',
      type: 'Follow',
      actor: ActivityPub::TagManager.instance.uri_for(recipient),
      object: ActivityPub::TagManager.instance.uri_for(sender),
    }
  end

  let(:json) do
    {
      '@context': 'https://www.w3.org/ns/activitystreams',
      id: 'foo',
      type: 'Reject',
      actor: ActivityPub::TagManager.instance.uri_for(sender),
      object: object_json,
    }.with_indifferent_access
  end

  describe '#perform' do
    subject { described_class.new(json, sender) }

    context 'rejecting a pending follow request by target' do
      before do
        Fabricate(:follow_request, account: recipient, target_account: sender)
        subject.perform
      end

      it 'does not create a follow relationship' do
        expect(recipient.following?(sender)).to be false
      end

      it 'removes the follow request' do
        expect(recipient.requested?(sender)).to be false
      end
    end

    context 'rejecting a pending follow request by uri' do
      before do
        Fabricate(:follow_request, account: recipient, target_account: sender, uri: 'bar')
        subject.perform
      end

      it 'does not create a follow relationship' do
        expect(recipient.following?(sender)).to be false
      end

      it 'removes the follow request' do
        expect(recipient.requested?(sender)).to be false
      end
    end

    context 'rejecting a pending follow request by uri only' do
      let(:object_json) { 'bar' }

      before do
        Fabricate(:follow_request, account: recipient, target_account: sender, uri: 'bar')
        subject.perform
      end

      it 'does not create a follow relationship' do
        expect(recipient.following?(sender)).to be false
      end

      it 'removes the follow request' do
        expect(recipient.requested?(sender)).to be false
      end
    end

    context 'rejecting an existing follow relationship by target' do
      before do
        Fabricate(:follow, account: recipient, target_account: sender)
        subject.perform
      end

      it 'removes the follow relationship' do
        expect(recipient.following?(sender)).to be false
      end

      it 'does not create a follow request' do
        expect(recipient.requested?(sender)).to be false
      end
    end

    context 'rejecting an existing follow relationship by uri' do
      before do
        Fabricate(:follow, account: recipient, target_account: sender, uri: 'bar')
        subject.perform
      end

      it 'removes the follow relationship' do
        expect(recipient.following?(sender)).to be false
      end

      it 'does not create a follow request' do
        expect(recipient.requested?(sender)).to be false
      end
    end

    context 'rejecting an existing follow relationship by uri only' do
      let(:object_json) { 'bar' }

      before do
        Fabricate(:follow, account: recipient, target_account: sender, uri: 'bar')
        subject.perform
      end

      it 'removes the follow relationship' do
        expect(recipient.following?(sender)).to be false
      end

      it 'does not create a follow request' do
        expect(recipient.requested?(sender)).to be false
      end
    end
  end

  context 'given a relay' do
    let!(:relay) { Fabricate(:relay, state: :pending, follow_activity_id: 'https://abc-123/456') }

    let(:json) do
      {
        '@context': 'https://www.w3.org/ns/activitystreams',
        id: 'foo',
        type: 'Reject',
        actor: ActivityPub::TagManager.instance.uri_for(sender),
        object: {
          id: 'https://abc-123/456',
          type: 'Follow',
          actor: ActivityPub::TagManager.instance.uri_for(recipient),
          object: ActivityPub::TagManager.instance.uri_for(sender),
        },
      }.with_indifferent_access
    end

    subject { described_class.new(json, sender) }

    it 'marks the relay as rejected' do
      subject.perform
      expect(relay.reload.rejected?).to be true
    end
  end
end

RSpec.describe ActivityPub::Activity::Reject, 'of a QuoteRequest' do
  subject { described_class.new(json, sender) }

  let(:sender) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/users/bob') }
  let(:recipient) { Fabricate(:account) }
  let(:status) { Fabricate(:status, account: recipient, text: 'Quoting') }
  let(:quoted_status) { Fabricate(:status, account: sender, uri: 'https://example.com/statuses/1') }
  let(:quote) { Fabricate(:quote, status: status, quoted_status: quoted_status) }

  let(:json) do
    {
      '@context': [
        'https://www.w3.org/ns/activitystreams',
        { QuoteRequest: 'https://w3id.org/fep/044f#QuoteRequest' },
      ],
      id: 'https://example.com/rejects/1',
      type: 'Reject',
      actor: ActivityPub::TagManager.instance.uri_for(sender),
      object: {
        id: quote.activity_uri,
        type: 'QuoteRequest',
        actor: ActivityPub::TagManager.instance.uri_for(recipient),
        object: ActivityPub::TagManager.instance.uri_for(quoted_status),
        instrument: ActivityPub::TagManager.instance.uri_for(status),
      },
    }.with_indifferent_access
  end

  before do
    allow(DistributionWorker).to receive(:perform_async)
    allow(ActivityPub::StatusUpdateDistributionWorker).to receive(:perform_async)
  end

  it 'marks the quote as rejected' do
    expect { subject.perform }.to change { quote.reload.state }.from('pending').to('rejected')
    expect(DistributionWorker).to have_received(:perform_async).with(status.id, { 'update' => true, 'skip_notifications' => true })
    expect(ActivityPub::StatusUpdateDistributionWorker).to_not have_received(:perform_async)
  end

  context 'when the quote had been accepted' do
    before { quote.update!(state: :accepted, approval_uri: 'https://example.com/approvals/1') }

    it 'marks the quote as revoked and tells remote servers it lost its authorization' do
      expect { subject.perform }.to change { quote.reload.state }.from('accepted').to('revoked')
      expect(quote.reload.approval_uri).to be_nil
      expect(ActivityPub::StatusUpdateDistributionWorker).to have_received(:perform_async).with(status.id, { 'updated_at' => be_a(String) })
    end
  end

  context 'when the quoted status is not from the sender of the Reject' do
    let(:quoted_status) { Fabricate(:status, account: Fabricate(:account, domain: 'other.example.com', uri: 'https://other.example.com/users/carol'), uri: 'https://other.example.com/statuses/1') }

    it 'does not change the quote' do
      expect { subject.perform }.to_not(change { quote.reload.state })
      expect(DistributionWorker).to_not have_received(:perform_async)
    end
  end

  context 'when the quoting post has been deleted' do
    before { status.discard }

    it 'does not raise and does not change the quote' do
      expect { subject.perform }.to_not(change { quote.reload.state })
    end
  end
end
