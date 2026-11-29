require 'rails_helper'

RSpec.describe ActivityPub::Activity::Accept do
  let(:sender)    { Fabricate(:account) }
  let(:recipient) { Fabricate(:account) }

  let(:json) do
    {
      '@context': 'https://www.w3.org/ns/activitystreams',
      id: 'foo',
      type: 'Accept',
      actor: ActivityPub::TagManager.instance.uri_for(sender),
      object: {
        id: 'bar',
        type: 'Follow',
        actor: ActivityPub::TagManager.instance.uri_for(recipient),
        object: ActivityPub::TagManager.instance.uri_for(sender),
      },
    }.with_indifferent_access
  end

  describe '#perform' do
    subject { described_class.new(json, sender) }

    before do
      allow(RemoteAccountRefreshWorker).to receive(:perform_async)
      Fabricate(:follow_request, account: recipient, target_account: sender)
      subject.perform
    end

    it 'creates a follow relationship' do
      expect(recipient.following?(sender)).to be true
    end

    it 'removes the follow request' do
      expect(recipient.requested?(sender)).to be false
    end

    it 'queues a refresh' do
      expect(RemoteAccountRefreshWorker).to have_received(:perform_async).with(sender.id)
    end
  end

  context 'given a relay' do
    let!(:relay) { Fabricate(:relay, state: :pending, follow_activity_id: 'https://abc-123/456') }

    let(:json) do
      {
        '@context': 'https://www.w3.org/ns/activitystreams',
        id: 'foo',
        type: 'Accept',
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

    it 'marks the relay as accepted' do
      subject.perform
      expect(relay.reload.accepted?).to be true
    end
  end
end

RSpec.describe ActivityPub::Activity::Accept, 'of a QuoteRequest' do
  subject { described_class.new(json, sender) }

  let(:sender) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/users/bob', inbox_url: 'https://example.com/users/bob/inbox') }
  let(:recipient) { Fabricate(:account) }
  let(:status) { Fabricate(:status, account: recipient, text: 'Quoting') }
  let(:quoted_status) { Fabricate(:status, account: sender, uri: 'https://example.com/statuses/1') }
  let(:quote) { Fabricate(:quote, status: status, quoted_status: quoted_status) }
  let(:approval_uri) { 'https://example.com/approvals/1' }
  let(:object_json) do
    {
      id: quote.activity_uri,
      type: 'QuoteRequest',
      actor: ActivityPub::TagManager.instance.uri_for(recipient),
      object: ActivityPub::TagManager.instance.uri_for(quoted_status),
      instrument: ActivityPub::TagManager.instance.uri_for(status),
    }
  end

  let(:json) do
    {
      '@context': [
        'https://www.w3.org/ns/activitystreams',
        { QuoteRequest: 'https://w3id.org/fep/044f#QuoteRequest' },
      ],
      id: 'https://example.com/accepts/1',
      type: 'Accept',
      actor: ActivityPub::TagManager.instance.uri_for(sender),
      object: object_json,
      result: approval_uri,
    }.with_indifferent_access
  end

  let(:authorization_json) do
    {
      '@context': [
        'https://www.w3.org/ns/activitystreams',
        {
          QuoteAuthorization: 'https://w3id.org/fep/044f#QuoteAuthorization',
          gts: 'https://gotosocial.org/ns#',
          interactingObject: { '@id': 'gts:interactingObject', '@type': '@id' },
          interactionTarget: { '@id': 'gts:interactionTarget', '@type': '@id' },
        },
      ],
      type: 'QuoteAuthorization',
      id: approval_uri,
      attributedTo: ActivityPub::TagManager.instance.uri_for(sender),
      interactingObject: ActivityPub::TagManager.instance.uri_for(status),
      interactionTarget: ActivityPub::TagManager.instance.uri_for(quoted_status),
    }
  end

  before do
    allow(DistributionWorker).to receive(:perform_async)
    allow(ActivityPub::StatusUpdateDistributionWorker).to receive(:perform_async)
    stub_request(:get, 'https://example.com/approvals/1').to_return(status: 200, body: authorization_json.to_json, headers: { 'Content-Type': 'application/activity+json' })
  end

  shared_examples 'ignored' do
    it 'does not mark the quote as approved and does not distribute an update' do
      expect { subject.perform }
        .to(not_change { quote.reload.state }
        .and(not_change { quote.reload.approval_uri }))
      expect(DistributionWorker).to_not have_received(:perform_async)
      expect(ActivityPub::StatusUpdateDistributionWorker).to_not have_received(:perform_async)
    end
  end

  it 'marks the quote as approved once the authorization is verified, and distributes an update' do
    expect { subject.perform }
      .to change { quote.reload.state }.from('pending').to('accepted')
      .and change { quote.reload.approval_uri }.to(approval_uri)
    expect(a_request(:get, approval_uri)).to have_been_made
    expect(DistributionWorker).to have_received(:perform_async).with(status.id, { 'update' => true, 'skip_notifications' => true })
    expect(ActivityPub::StatusUpdateDistributionWorker).to have_received(:perform_async).with(status.id, { 'updated_at' => be_a(String) })
  end

  it 'signs the request for the authorization as the author of the quoting post' do
    subject.perform

    expect(a_request(:get, approval_uri).with { |req| req.headers['Signature']&.include?("#{ActivityPub::TagManager.instance.uri_for(recipient)}#main-key") }).to have_been_made
  end

  context 'when the QuoteRequest is referenced by its identifier' do
    let(:object_json) { quote.activity_uri }

    it 'marks the quote as approved' do
      expect { subject.perform }.to change { quote.reload.state }.from('pending').to('accepted')
    end
  end

  context 'when the authorization does not match the quote' do
    before do
      stub_request(:get, approval_uri).to_return(status: 200, body: authorization_json.merge(interactingObject: 'https://example.com/statuses/other').to_json, headers: { 'Content-Type': 'application/activity+json' })
    end

    include_examples 'ignored'
  end

  context 'when the authorization does not exist' do
    before do
      stub_request(:get, approval_uri).to_return(status: 404)
    end

    it 'keeps the quote pending, so that a later Accept can be taken into account' do
      expect { subject.perform }.to_not(change { quote.reload.state })
      expect(DistributionWorker).to_not have_received(:perform_async)
      expect(ActivityPub::StatusUpdateDistributionWorker).to_not have_received(:perform_async)

      stub_request(:get, approval_uri).to_return(status: 200, body: authorization_json.to_json, headers: { 'Content-Type': 'application/activity+json' })
      described_class.new(json, sender).perform

      expect(quote.reload.state).to eq 'accepted'
    end
  end

  context 'when the authorization is not served as ActivityPub' do
    before do
      stub_request(:get, approval_uri).to_return(status: 200, body: '<html></html>', headers: { 'Content-Type': 'text/html' })
    end

    it 'keeps the quote pending' do
      expect { subject.perform }.to_not(change { quote.reload.state })
    end
  end

  context 'when the authorization cannot be fetched for now' do
    before do
      stub_request(:get, approval_uri).to_return(status: 503)
    end

    it 'raises so that the Accept is processed again later, and keeps the quote pending' do
      expect { subject.perform }.to raise_error(Mastodon::UnexpectedResponseError)
      expect(quote.reload.state).to eq 'pending'
    end
  end

  context 'when the quoted status is not from the sender of the Accept' do
    let(:quoted_status) { Fabricate(:status, account: Fabricate(:account, domain: 'other.example.com', uri: 'https://other.example.com/users/carol'), uri: 'https://other.example.com/statuses/1') }

    include_examples 'ignored'
  end

  context 'when the quoting status is not local' do
    let(:status) { Fabricate(:status, account: Fabricate(:account, domain: 'foobar.com', uri: 'https://foobar.com/users/dave'), uri: 'https://foobar.com/statuses/1') }
    let(:quote) { Fabricate(:quote, status: status, quoted_status: quoted_status, activity_uri: 'https://foobar.com/quote_requests/1') }

    include_examples 'ignored'
  end

  context 'when the result is on another host' do
    let(:approval_uri) { 'https://other.example.com/approvals/1' }

    include_examples 'ignored'
  end

  context 'when the result is missing' do
    let(:approval_uri) { nil }

    include_examples 'ignored'
  end

  context 'when the quote is no longer pending' do
    before { quote.update!(state: :rejected) }

    include_examples 'ignored'
  end
end
