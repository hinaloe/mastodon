# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActivityPub::Activity::FeatureRequest do
  let(:sender)    { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/actor/1', inbox_url: 'https://example.com/actor/1/inbox') }
  let(:recipient) { Fabricate(:account, discoverable:) }
  let(:discoverable) { true }
  let(:collection) { Fabricate(:remote_collection, account: sender) }

  let(:json) do
    {
      '@context' => [
        'https://www.w3.org/ns/activitystreams',
      ],
      'id' => 'https://example.com/feature_requests/1',
      'type' => 'FeatureRequest',
      'actor' => sender.uri,
      'object' => ActivityPub::TagManager.instance.uri_for(recipient),
      'instrument' => collection.uri,
    }
  end

  around do |example|
    Sidekiq::Testing.fake! { example.run }
  end

  def delivered_activities(type)
    ActivityPub::DeliveryWorker.jobs.filter_map do |job|
      body = JSON.parse(job['args'][0])
      body if body['type'] == type && job['args'][1] == recipient.id && job['args'][2] == sender.inbox_url
    end
  end

  describe '#perform' do
    subject { described_class.new(json, sender) }

    context 'when recipient is discoverable' do
      it 'records the consent and sends an `Accept` with the authorization' do
        expect { subject.perform }.to change(collection.collection_items, :count).by(1)

        collection_item = collection.collection_items.last
        expect(collection_item).to be_accepted
        expect(collection_item.account).to eq recipient
        expect(collection_item.activity_uri).to eq 'https://example.com/feature_requests/1'
        expect(collection_item.uri).to be_nil

        expect(delivered_activities('Accept')).to contain_exactly(a_hash_including(
          'object' => 'https://example.com/feature_requests/1',
          'to' => sender.uri,
          'actor' => ActivityPub::TagManager.instance.uri_for(recipient),
          'result' => ActivityPub::TagManager.instance.feature_authorization_uri_for(collection_item)
        ))
      end

      context 'when the request is repeated' do
        before do
          described_class.new(json, sender).perform
          ActivityPub::DeliveryWorker.clear
        end

        it 'only sends the `Accept` again' do
          expect { described_class.new(json.merge('id' => 'https://example.com/feature_requests/2'), sender).perform }
            .to_not change(CollectionItem, :count)

          expect(delivered_activities('Accept')).to contain_exactly(a_hash_including('object' => 'https://example.com/feature_requests/2'))
        end
      end

      context 'when the recipient revoked a previous inclusion' do
        before do
          Fabricate(:collection_item, collection:, account: recipient, state: :revoked)
        end

        it 'keeps it revoked and sends a `Reject`' do
          expect { subject.perform }.to_not change(CollectionItem, :count)

          expect(collection.collection_items.find_by(account: recipient)).to be_revoked
          expect(delivered_activities('Reject').size).to eq 1
        end
      end

      context 'when the author of the collection forgot a revoked inclusion' do
        let(:collection_item) { Fabricate(:collection_item, collection:, account: recipient, uri: 'https://example.com/featured_items/1') }

        before do
          sender.update!(collections_url: 'https://example.com/actor/1/collections')
          RevokeCollectionItemService.new.call(collection_item)
          ActivityPub::DeliveryWorker.clear
        end

        def remove(object, target)
          ActivityPub::Activity::Remove.new({ 'id' => 'https://example.com/remove/1', 'type' => 'Remove', 'actor' => sender.uri, 'object' => object, 'target' => target }, sender).perform
        end

        shared_examples 'still refused' do
          it 'sends a `Reject` and does not feature the recipient again' do
            subject.perform

            expect(delivered_activities('Accept')).to be_empty
            expect(delivered_activities('Reject').size).to eq 1
            expect(CollectionItem.where(account: recipient).accepted).to_not exist
          end
        end

        context 'when the item was removed' do
          before { remove(collection_item.uri, collection.uri) }

          it_behaves_like 'still refused'
        end

        context 'when the collection was updated without the item' do
          before do
            ActivityPub::ProcessFeaturedCollectionService.new.call(sender, {
              'id' => collection.uri,
              'type' => 'FeaturedCollection',
              'attributedTo' => sender.uri,
              'name' => collection.name,
              'totalItems' => 0,
              'orderedItems' => [],
            })
          end

          it_behaves_like 'still refused'
        end

        context 'when the collection was removed' do
          before do
            remove(collection.uri, sender.collections_url)

            stub_request(:get, collection.uri).to_return(status: 200, headers: { 'Content-Type' => 'application/activity+json' }, body: Oj.dump({
              '@context' => 'https://www.w3.org/ns/activitystreams',
              'id' => collection.uri,
              'type' => 'FeaturedCollection',
              'attributedTo' => sender.uri,
              'name' => 'Recreated',
              'totalItems' => 0,
              'orderedItems' => [],
            }))
          end

          it 'refetches the collection' do
            expect { subject.perform }.to change { sender.collections.where(uri: collection.uri).count }.from(0).to(1)
          end

          it_behaves_like 'still refused'
        end
      end

      context 'when the recipient blocks the sender' do
        before { recipient.block!(sender) }

        it 'sends a `Reject`' do
          expect { subject.perform }.to_not change(CollectionItem, :count)

          expect(delivered_activities('Reject').size).to eq 1
        end
      end
    end

    context 'when recipient is not discoverable' do
      let(:discoverable) { false }

      it 'sends a `Reject` activity' do
        expect { subject.perform }.to_not change(CollectionItem, :count)

        expect(delivered_activities('Reject')).to contain_exactly(a_hash_including(
          'object' => 'https://example.com/feature_requests/1',
          'to' => sender.uri
        ))
        expect(delivered_activities('Reject').first['id']).to start_with("#{ActivityPub::TagManager.instance.uri_for(recipient)}#rejects/feature_requests/")
      end

      context 'when the recipient chose to let anyone feature them' do
        before { recipient.update!(feature_approval_policy: Account.feature_approval_policy_for('public')) }

        it 'sends an `Accept` activity' do
          subject.perform

          expect(delivered_activities('Accept').size).to eq 1
        end
      end

      context 'when an inclusion was accepted before the policy changed' do
        let!(:collection_item) { Fabricate(:collection_item, collection:, account: recipient, state: :accepted) }

        it 'revokes it and sends a `Reject`' do
          subject.perform

          expect(collection_item.reload).to be_revoked
          expect(delivered_activities('Reject').size).to eq 1
          expect(delivered_activities('Delete').size).to eq 1
        end
      end
    end

    context 'when the recipient only lets followers feature them' do
      let(:recipient) { Fabricate(:account, feature_approval_policy: Account.feature_approval_policy_for('followers')) }

      it 'refuses requests from others' do
        subject.perform

        expect(delivered_activities('Reject').size).to eq 1
      end

      it 'accepts requests from followers' do
        sender.follow!(recipient)
        subject.perform

        expect(delivered_activities('Accept').size).to eq 1
      end
    end

    context 'when the object is not a local account' do
      let(:json) { super().merge('object' => sender.uri) }

      it 'does nothing' do
        expect { subject.perform }.to_not change(CollectionItem, :count)
        expect(ActivityPub::DeliveryWorker.jobs).to be_empty
      end
    end

    context 'when the collection belongs to another account' do
      let(:collection) { Fabricate(:remote_collection) }

      before do
        stub_request(:get, collection.uri).to_return_json(
          status: 200,
          body: {
            '@context' => 'https://www.w3.org/ns/activitystreams',
            'id' => collection.uri,
            'type' => 'FeaturedCollection',
            'attributedTo' => collection.account.uri,
            'name' => collection.name,
          },
          headers: { 'Content-Type' => 'application/activity+json' }
        )
      end

      it 'does nothing' do
        expect { subject.perform }.to_not change(CollectionItem, :count)
        expect(ActivityPub::DeliveryWorker.jobs).to be_empty
      end
    end

    context 'when the request does not come from the server of its sender' do
      let(:json) { super().merge('id' => 'https://other.example.com/feature_requests/1') }

      it 'does nothing' do
        expect { subject.perform }.to_not change(CollectionItem, :count)
        expect(ActivityPub::DeliveryWorker.jobs).to be_empty
      end
    end

    context 'when the collection is not yet known' do
      let(:collection) { instance_double(Collection, uri: 'https://example.com/collections/1') }
      let(:stubbed_service) do
        service = instance_double(ActivityPub::FetchRemoteFeaturedCollectionService)
        allow(service).to receive(:call) do
          Fabricate(:remote_collection, account: sender, uri: collection.uri)
        end
        service
      end

      before do
        allow(ActivityPub::FetchRemoteFeaturedCollectionService).to receive(:new).and_return(stubbed_service)
      end

      it 'fetches the collection before handling the request' do
        subject.perform

        expect(stubbed_service).to have_received(:call).with('https://example.com/collections/1', request_id: nil)
        expect(delivered_activities('Accept').size).to eq 1
      end
    end
  end
end
