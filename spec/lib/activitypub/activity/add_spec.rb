require 'rails_helper'

RSpec.describe ActivityPub::Activity::Add do
  let(:sender) { Fabricate(:account, featured_collection_url: 'https://example.com/featured', domain: 'example.com') }
  let(:status) { Fabricate(:status, account: sender, visibility: :private) }

  let(:json) do
    {
      '@context': 'https://www.w3.org/ns/activitystreams',
      id: 'foo',
      type: 'Add',
      actor: ActivityPub::TagManager.instance.uri_for(sender),
      object: ActivityPub::TagManager.instance.uri_for(status),
      target: sender.featured_collection_url,
    }.with_indifferent_access
  end

  describe '#perform' do
    subject { described_class.new(json, sender) }

    it 'creates a pin' do
      subject.perform
      expect(sender.pinned?(status)).to be true
    end

    context 'when adding a featured hashtag, as Mastodon 4.0 and later do' do
      let(:json) do
        {
          '@context': 'https://www.w3.org/ns/activitystreams',
          type: 'Add',
          actor: ActivityPub::TagManager.instance.uri_for(sender),
          object: { type: 'Hashtag', href: 'https://example.com/tags/test', name: '#test' },
          target: sender.featured_collection_url,
        }.with_indifferent_access
      end

      it 'ignores it without raising' do
        expect { subject.perform }.to_not raise_error
        expect(sender.pinned_statuses).to be_empty
      end
    end

    context 'when status was not known before' do
      let(:service_stub) { double }

      let(:json) do
        {
          '@context': 'https://www.w3.org/ns/activitystreams',
          id: 'foo',
          type: 'Add',
          actor: ActivityPub::TagManager.instance.uri_for(sender),
          object: 'https://example.com/unknown',
          target: sender.featured_collection_url,
        }.with_indifferent_access
      end

      before do
        allow(ActivityPub::FetchRemoteStatusService).to receive(:new).and_return(service_stub)
      end

      context 'when there is a local follower' do
        before do
          account = Fabricate(:account)
          account.follow!(sender)
        end

        it 'fetches the status and pins it' do
          allow(service_stub).to receive(:call) do |uri, id: true, on_behalf_of: nil, request_id: nil|
            expect(uri).to eq 'https://example.com/unknown'
            expect(id).to eq true
            expect(on_behalf_of&.following?(sender)).to eq true
            status
          end
          subject.perform
          expect(service_stub).to have_received(:call)
          expect(sender.pinned?(status)).to be true
        end
      end

      context 'when there is no local follower' do
        it 'tries to fetch the status' do
          allow(service_stub).to receive(:call) do |uri, id: true, on_behalf_of: nil, request_id: nil|
            expect(uri).to eq 'https://example.com/unknown'
            expect(id).to eq true
            expect(on_behalf_of).to eq nil
            nil
          end
          subject.perform
          expect(service_stub).to have_received(:call)
          expect(sender.pinned?(status)).to be false
        end
      end
    end
  end

  context 'when the target is the `featuredCollections` collection' do
    subject { described_class.new(activity_json, account) }

    let(:account) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/actor/1', collections_url: 'https://example.com/actor/1/featured_collections') }
    let(:featured_collection_json) do
      {
        '@context' => 'https://www.w3.org/ns/activitystreams',
        'id' => 'https://example.com/featured_collections/1',
        'type' => 'FeaturedCollection',
        'attributedTo' => account.uri,
        'name' => 'Cool people',
        'summary' => 'People you should follow.',
        'totalItems' => 0,
        'sensitive' => false,
        'discoverable' => true,
        'published' => '2026-03-09T15:19:25Z',
      }
    end
    let(:activity_json) do
      {
        '@context' => 'https://www.w3.org/ns/activitystreams',
        'type' => 'Add',
        'actor' => account.uri,
        'target' => 'https://example.com/actor/1/featured_collections',
        'object' => featured_collection_json,
      }
    end

    it 'stores the collection' do
      expect { subject.perform }.to change(account.collections, :count).by(1)
      expect(account.collections.first.name).to eq 'Cool people'
    end

    context 'when the collection is only referenced' do
      let(:activity_json) { super().merge('object' => featured_collection_json['id']) }

      before do
        stub_request(:get, featured_collection_json['id'])
          .to_return_json(status: 200, body: featured_collection_json, headers: { 'Content-Type' => 'application/activity+json' })
      end

      it 'fetches and stores the collection' do
        expect { subject.perform }.to change(account.collections, :count).by(1)
      end

      context 'when the collection is on another server' do
        let(:activity_json) { super().merge('object' => 'https://other.example.com/featured_collections/1') }

        before { stub_request(:get, 'https://other.example.com/featured_collections/1') }

        it 'does not fetch it' do
          expect { subject.perform }.to_not change(Collection, :count)
          expect(a_request(:get, 'https://other.example.com/featured_collections/1')).to_not have_been_made
        end
      end
    end

    context 'when the target has no id and the account does not announce featured collections' do
      let(:account) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/actor/1', collections_url: nil) }
      let(:activity_json) { super().merge('target' => { 'type' => 'OrderedCollection' }) }

      it 'ignores the activity' do
        expect { subject.perform }.to_not change(Collection, :count)
      end
    end

    context 'when the account does not announce featured collections' do
      let(:account) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/actor/1', collections_url: '') }

      it 'ignores the activity' do
        expect { subject.perform }.to_not change(Collection, :count)
      end
    end
  end

  context 'when the target is a collection' do
    subject { described_class.new(activity_json, collection.account) }

    let(:collection) { Fabricate(:remote_collection) }
    let(:featured_item_json) do
      {
        '@context' => 'https://www.w3.org/ns/activitystreams',
        'id' => 'https://other.example.com/featured_item/1',
        'type' => 'FeaturedItem',
        'featuredObject' => 'https://example.com/actor/1',
        'featureAuthorization' => 'https://example.com/auth/1',
      }
    end
    let(:activity_json) do
      {
        '@context' => 'https://www.w3.org/ns/activitystreams',
        'type' => 'Add',
        'actor' => collection.account.uri,
        'target' => collection.uri,
        'object' => featured_item_json,
      }
    end
    let(:stubbed_service) do
      instance_double(ActivityPub::ProcessFeaturedItemService, call: true)
    end

    before do
      allow(ActivityPub::ProcessFeaturedItemService).to receive(:new).and_return(stubbed_service)
    end

    it 'determines the correct collection and calls the service' do
      subject.perform

      expect(stubbed_service).to have_received(:call).with(collection, featured_item_json, request_id: nil)
    end

    context 'when the collection belongs to someone else' do
      subject { described_class.new(activity_json, Fabricate(:account, domain: 'example.com')) }

      it 'ignores the activity' do
        subject.perform

        expect(stubbed_service).to_not have_received(:call)
      end
    end
  end
end
