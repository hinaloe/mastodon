# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActivityPub::ProcessFeaturedItemService do
  subject { described_class.new }

  let(:collection) { Fabricate(:remote_collection, uri: 'https://other.example.com/collection/1') }
  let(:position) { 3 }
  let(:account) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/actor/1') }
  let(:featured_object_uri) { account.uri }
  let(:feature_authorization_uri) { 'https://example.com/auth/1' }
  let(:featured_item_json) do
    {
      '@context' => 'https://www.w3.org/ns/activitystreams',
      'id' => 'https://other.example.com/featured_item/1',
      'type' => 'FeaturedItem',
      'featuredObject' => featured_object_uri,
      'featureAuthorization' => feature_authorization_uri,
      'published' => '2026-04-16T01:00:00Z',
    }
  end
  let(:stubbed_service) do
    instance_double(ActivityPub::VerifyFeaturedItemService, call: true)
  end

  before do
    allow(ActivityPub::VerifyFeaturedItemService).to receive(:new).and_return(stubbed_service)
  end

  shared_examples 'non-matching URIs' do
    context "when the item's URI does not match the collection's" do
      let(:collection) { Fabricate(:remote_collection) }

      it 'does not create a collection item and returns `nil`' do
        expect do
          expect(subject.call(collection, object, position:)).to be_nil
        end.to_not change(CollectionItem, :count)
      end
    end

    # GHSA-vg36-gxjg-2v46
    context 'when the actor URI does not match the approval URI' do
      let(:feature_authorization_uri) { 'https://other.example.com/auth/1' }

      it 'does not create a collection item and returns `nil`' do
        expect do
          expect(subject.call(collection, object, position:)).to be_nil
        end.to_not change(CollectionItem, :count)
        expect(stubbed_service).to_not have_received(:call)
      end
    end
  end

  context 'when the collection item is inlined' do
    let(:object) { featured_item_json }

    it_behaves_like 'non-matching URIs'

    context 'when item does not yet exist' do
      context 'when a position is given' do
        it 'creates and verifies the item' do
          expect { subject.call(collection, object, position:) }.to change(collection.collection_items, :count).by(1)

          expect(stubbed_service).to have_received(:call).with(anything, feature_authorization_uri, request_id: nil)

          new_item = collection.collection_items.last
          expect(new_item.object_uri).to eq 'https://example.com/actor/1'
          expect(new_item.approval_uri).to be_nil
          expect(new_item.created_at).to eq Time.utc(2026, 4, 16, 1)
          expect(new_item.position).to eq 3
        end
      end

      context 'when no position is given' do
        it 'creates the item' do
          expect { subject.call(collection, object) }.to change(collection.collection_items, :count).by(1)
          new_item = collection.collection_items.last

          expect(new_item.position).to eq 1
        end
      end

      context "when the collection's item count is already at the limit" do
        before do
          stub_const('ActivityPub::ProcessFeaturedCollectionService::ITEMS_LIMIT', 3)
          Fabricate.times(3, :collection_item, collection:)
        end

        it 'does not create an item' do
          expect { subject.call(collection, object) }.to_not change(collection.collection_items, :count)
        end
      end

      context 'when the item has no authorization' do
        let(:feature_authorization_uri) { nil }

        it 'does not create an item' do
          expect { subject.call(collection, object) }.to_not change(CollectionItem, :count)
        end
      end
    end

    context 'when item exists' do
      let!(:collection_item) do
        Fabricate(:collection_item, collection:, uri: featured_item_json['id'], position: 2)
      end

      context 'when no position is given' do
        it 'does not change the position' do
          expect { subject.call(collection, object) }.to_not change(collection.collection_items, :count)

          expect(collection_item.reload.position).to eq 2
        end
      end

      context 'when a different position is given' do
        it 'updates the position' do
          expect { subject.call(collection, object, position:) }.to_not change(collection.collection_items, :count)

          expect(collection_item.reload.position).to eq 3
        end
      end
    end

    context 'when the item was verified recently' do
      let!(:collection_item) do
        Fabricate(:collection_item, collection:, account:, uri: featured_item_json['id'], object_uri: account.uri, approval_uri: feature_authorization_uri, approval_last_verified_at: 1.hour.ago)
      end

      it 'does not verify it again' do
        subject.call(collection, object)

        expect(stubbed_service).to_not have_received(:call)
      end

      context 'when the item points to another authorization' do
        before { collection_item.update!(approval_uri: 'https://example.com/auth/2') }

        it 'verifies it again' do
          subject.call(collection, object)

          expect(stubbed_service).to have_received(:call).with(collection_item, feature_authorization_uri, request_id: nil)
        end
      end

      context 'when the verification is old' do
        before { collection_item.update!(approval_last_verified_at: 2.days.ago) }

        it 'verifies it again' do
          subject.call(collection, object)

          expect(stubbed_service).to have_received(:call)
        end
      end
    end

    context 'when a local account consented to be featured' do
      let!(:collection_item) do
        Fabricate(:collection_item, collection:, state: :accepted, uri: nil)
      end
      let(:featured_object_uri) { ActivityPub::TagManager.instance.uri_for(collection_item.account) }
      let(:feature_authorization_uri) { "#{ActivityPub::TagManager.instance.uri_for(collection_item.account)}/feature_authorizations/#{collection_item.id}" }

      it 'updates the URI of the existing record without verifying it' do
        expect { subject.call(collection, object, position:) }.to_not change(collection.collection_items, :count)
        expect(collection_item.reload.uri).to eq 'https://other.example.com/featured_item/1'
        expect(collection_item).to be_accepted
        expect(stubbed_service).to_not have_received(:call)
      end
    end

    context 'when a local account did not consent to be featured' do
      let(:local_account) { Fabricate(:account) }
      let(:featured_object_uri) { ActivityPub::TagManager.instance.uri_for(local_account) }
      let(:feature_authorization_uri) { "#{ActivityPub::TagManager.instance.uri_for(local_account)}/feature_authorizations/1" }

      it 'does not create an item' do
        expect { subject.call(collection, object, position:) }.to_not change(CollectionItem, :count)
        expect(stubbed_service).to_not have_received(:call)
      end

      context 'when the account revoked its consent' do
        let!(:collection_item) do
          Fabricate(:collection_item, collection:, account: local_account, state: :revoked, uri: nil)
        end

        it 'keeps it revoked' do
          expect { subject.call(collection, object, position:) }.to_not change(CollectionItem, :count)
          expect(collection_item.reload).to be_revoked
        end
      end

      context 'when the account revoked its consent to an item already added' do
        let!(:collection_item) do
          Fabricate(:collection_item, collection:, account: local_account, state: :revoked, uri: featured_item_json['id'])
        end

        it 'keeps it revoked' do
          expect { subject.call(collection, object, position:) }.to_not change(CollectionItem, :count)
          expect(collection_item.reload).to be_revoked
          expect(stubbed_service).to_not have_received(:call)
        end
      end
    end

    context 'when featured object is of an unsupported type' do
      let(:hashtag_json) do
        {
          '@context' => 'https://www.w3.org/ns/activitystreams',
          'id' => 'https://example.com/hashtags/people',
          'type' => 'Hashtag',
          'name' => '#people',
        }
      end
      let(:featured_object_uri) { hashtag_json['id'] }

      before do
        stub_request(:get, featured_object_uri)
          .to_return_json(
            status: 200,
            body: hashtag_json,
            headers: { 'Content-Type' => 'application/activity+json' }
          )
      end

      it 'does not create a collection item and returns `nil`' do
        expect do
          expect(subject.call(collection, object, position:)).to be_nil
        end.to_not change(CollectionItem, :count)
      end
    end

    context 'when featured object cannot be fetched' do
      let(:featured_object_uri) { 'https://example.com/hashtags/people' }

      before do
        stub_request(:get, featured_object_uri)
          .to_return(status: 404)
      end

      it 'does not create a collection item and returns `nil`' do
        expect do
          expect(subject.call(collection, object, position:)).to be_nil
        end.to_not change(CollectionItem, :count)
      end
    end
  end

  context 'when only the id of the collection item is given' do
    let(:object) { featured_item_json['id'] }
    let(:featured_item_request) do
      stub_request(:get, object)
        .to_return_json(
          status: 200,
          body: featured_item_json,
          headers: { 'Content-Type' => 'application/activity+json' }
        )
    end

    before do
      featured_item_request
    end

    it_behaves_like 'non-matching URIs'

    context 'when the item is not on the server of the collection' do
      let(:collection) { Fabricate(:remote_collection) }

      it 'does not fetch it' do
        subject.call(collection, object, position:)

        expect(featured_item_request).to_not have_been_requested
      end
    end

    it 'fetches the collection item' do
      expect { subject.call(collection, object, position:) }.to change(collection.collection_items, :count).by(1)

      expect(featured_item_request).to have_been_requested

      new_item = collection.collection_items.last
      expect(new_item.object_uri).to eq 'https://example.com/actor/1'
      expect(new_item.approval_uri).to be_nil
    end
  end
end
