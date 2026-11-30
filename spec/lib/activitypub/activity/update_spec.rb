require 'rails_helper'

RSpec.describe ActivityPub::Activity::Update do
  let!(:sender) { Fabricate(:account) }

  before do
    sender.update!(uri: ActivityPub::TagManager.instance.uri_for(sender))
  end

  subject { described_class.new(json, sender) }

  describe '#perform' do
    context 'with an Actor object' do
      let(:modified_sender) do
        sender.tap do |modified_sender|
          modified_sender.display_name = 'Totally modified now'
        end
      end

      let(:actor_json) do
        ActiveModelSerializers::SerializableResource.new(modified_sender, serializer: ActivityPub::ActorSerializer, adapter: ActivityPub::Adapter).as_json
      end

      let(:json) do
        {
          '@context': 'https://www.w3.org/ns/activitystreams',
          id: 'foo',
          type: 'Update',
          actor: ActivityPub::TagManager.instance.uri_for(sender),
          object: actor_json,
        }.with_indifferent_access
      end

      before do
        stub_request(:get, actor_json[:outbox]).to_return(status: 404)
        stub_request(:get, actor_json[:followers]).to_return(status: 404)
        stub_request(:get, actor_json[:following]).to_return(status: 404)
        stub_request(:get, actor_json[:featured]).to_return(status: 404)

        subject.perform
      end

      it 'updates profile' do
        expect(sender.reload.display_name).to eq 'Totally modified now'
      end
    end

    context 'with a Question object' do
      let!(:at_time) { Time.now.utc }
      let!(:status) { Fabricate(:status, account: sender, poll: Poll.new(account: sender, options: %w(Bar Baz), cached_tallies: [0, 0], expires_at: at_time + 5.days)) }

      let(:json) do
        {
          '@context': 'https://www.w3.org/ns/activitystreams',
          id: 'foo',
          type: 'Update',
          actor: ActivityPub::TagManager.instance.uri_for(sender),
          object: {
            type: 'Question',
            id: ActivityPub::TagManager.instance.uri_for(status),
            content: 'Foo',
            endTime: (at_time + 5.days).iso8601,
            oneOf: [
              {
                type: 'Note',
                name: 'Bar',
                replies: {
                  type: 'Collection',
                  totalItems: 0,
                },
              },

              {
                type: 'Note',
                name: 'Baz',
                replies: {
                  type: 'Collection',
                  totalItems: 12,
                },
              },
            ],
          },
        }.with_indifferent_access
      end

      before do
        status.update!(uri: ActivityPub::TagManager.instance.uri_for(status))
        subject.perform
      end

      it 'updates poll numbers' do
        expect(status.preloadable_poll.cached_tallies).to eq [0, 12]
      end

      it 'does not set status as edited' do
        expect(status.edited_at).to be_nil
      end
    end

    context 'with an edited Note' do
      let!(:sender) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/actor') }
      let!(:status) { Fabricate(:status, account: sender, text: 'Hello world', uri: 'https://example.com/statuses/1', created_at: 1.hour.ago) }

      let(:json) do
        {
          '@context': 'https://www.w3.org/ns/activitystreams',
          id: 'foo',
          type: 'Update',
          actor: ActivityPub::TagManager.instance.uri_for(sender),
          signature: { type: 'RsaSignature2017', signatureValue: 'foo' },
          object: {
            type: 'Note',
            id: ActivityPub::TagManager.instance.uri_for(status),
            content: 'Hello universe',
            updated: Time.now.utc.iso8601,
          },
        }.with_indifferent_access
      end

      before do
        allow(ActivityPub::Forwarder).to receive(:new).and_call_original
        subject.perform
      end

      it 'forwards the signed Update activity rather than its object' do
        expect(ActivityPub::Forwarder).to have_received(:new).with(sender, hash_including('type' => 'Update', 'signature' => anything), status)
      end
    end

    context 'with an edited Note that was not known before' do
      let!(:sender) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/actor') }
      let!(:recipient) { Fabricate(:account) }
      let(:published) { 1.hour.ago.utc }

      let(:json) do
        {
          '@context': 'https://www.w3.org/ns/activitystreams',
          id: 'foo',
          type: 'Update',
          actor: ActivityPub::TagManager.instance.uri_for(sender),
          object: {
            type: 'Note',
            id: 'https://example.com/statuses/2',
            attributedTo: ActivityPub::TagManager.instance.uri_for(sender),
            content: 'Hello @recipient',
            published: published.iso8601,
            updated: Time.now.utc.iso8601,
            to: ActivityPub::TagManager.instance.uri_for(recipient),
            tag: [{ type: 'Mention', href: ActivityPub::TagManager.instance.uri_for(recipient) }],
          },
        }.with_indifferent_access
      end

      before do
        subject.perform
      end

      it 'creates the post with the new mention' do
        status = sender.statuses.find_by(uri: 'https://example.com/statuses/2')
        expect(status).to_not be_nil
        expect(status.mentions.map(&:account)).to include(recipient)
      end

      context 'when the post is older than a day' do
        let(:published) { 2.days.ago.utc }

        it 'ignores it' do
          expect(sender.statuses.find_by(uri: 'https://example.com/statuses/2')).to be_nil
        end
      end

      context 'when the sender is suspended' do
        let!(:sender) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/actor', suspended: true) }

        it 'does not create the post' do
          expect(Status.find_by(uri: 'https://example.com/statuses/2')).to be_nil
        end
      end
    end

    context 'with an edited Article' do
      let!(:sender) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/actor') }
      let!(:status) { Fabricate(:status, account: sender, text: '<h2>Old title</h2>', uri: 'https://example.com/articles/1', created_at: 1.hour.ago) }

      let(:json) do
        {
          '@context': 'https://www.w3.org/ns/activitystreams',
          id: 'foo',
          type: 'Update',
          actor: ActivityPub::TagManager.instance.uri_for(sender),
          object: {
            type: 'Article',
            id: 'https://example.com/articles/1',
            name: 'New title',
            summary: '<p>New summary</p>',
            content: 'Long text that is not shown',
            updated: Time.now.utc.iso8601,
          },
        }.with_indifferent_access
      end

      before do
        stub_request(:get, 'https://example.com/articles/1').to_return(status: 404)
        subject.perform
      end

      it 'updates the converted text' do
        expect(status.reload.text).to start_with "<h2>New title</h2>\n\n<p>New summary</p>\n\n"
        expect(status.edited_at).to_not be_nil
      end
    end
  end

  context 'with a `FeaturedCollection` object' do
    subject { described_class.new(json, sender) }

    let(:sender) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/actor/1') }
    let(:collection) { Fabricate(:remote_collection, account: sender, name: 'old name', discoverable: false) }
    let(:featured_collection_json) do
      {
        '@context' => 'https://www.w3.org/ns/activitystreams',
        'id' => collection.uri,
        'type' => 'FeaturedCollection',
        'attributedTo' => sender.uri,
        'name' => 'Cool people',
        'summary' => 'People you should follow.',
        'totalItems' => 0,
        'sensitive' => false,
        'discoverable' => true,
        'published' => '2026-03-09T15:19:25Z',
        'updated' => Time.now.utc.iso8601,
      }
    end
    let(:json) do
      {
        '@context' => 'https://www.w3.org/ns/activitystreams',
        'type' => 'Update',
        'actor' => sender.uri,
        'object' => featured_collection_json,
      }
    end

    it 'updates the collection' do
      expect { subject.perform }
        .to change { collection.reload.name }.to('Cool people')
        .and change { collection.reload.discoverable }.to(true)
    end

    context 'when the collection belongs to another server' do
      let(:sender) { Fabricate(:account, domain: 'other.example.com', uri: 'https://other.example.com/actor/1') }
      let(:collection) { Fabricate(:remote_collection, name: 'old name') }

      it 'does not update it' do
        expect { subject.perform }.to_not(change { collection.reload.name })
      end
    end
  end
end
