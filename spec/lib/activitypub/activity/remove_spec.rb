require 'rails_helper'

RSpec.describe ActivityPub::Activity::Remove do
  let(:sender) { Fabricate(:account, featured_collection_url: 'https://example.com/featured') }
  let(:status) { Fabricate(:status, account: sender) }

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

    before do
      StatusPin.create!(account: sender, status: status)
      subject.perform
    end

    it 'removes a pin' do
      expect(sender.pinned?(status)).to be false
    end
  end

  context 'when the target is the `featuredCollections` collection' do
    subject { described_class.new(json, account) }

    let(:account) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/actor/1', collections_url: 'https://example.com/actor/1/featured_collections') }
    let!(:collection) { Fabricate(:remote_collection, account: account) }
    let(:json) do
      {
        '@context' => 'https://www.w3.org/ns/activitystreams',
        'type' => 'Remove',
        'actor' => account.uri,
        'target' => account.collections_url,
        'object' => collection.uri,
      }
    end

    it 'removes the collection' do
      expect { subject.perform }.to change(Collection, :count).by(-1)
    end

    context 'when the target has no id and the account announces no collections' do
      let(:account) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/actor/1', collections_url: nil) }
      let(:json) { super().merge('target' => { 'type' => 'OrderedCollection' }) }

      it 'keeps the collection' do
        expect { subject.perform }.to_not change(Collection, :count)
      end
    end

    context 'when the collection belongs to someone else' do
      let!(:collection) { Fabricate(:remote_collection) }

      it 'keeps the collection' do
        expect { subject.perform }.to_not change(Collection, :count)
      end
    end
  end

  context 'when the target is a collection' do
    subject { described_class.new(json, collection.account) }

    let(:collection) { Fabricate(:remote_collection) }
    let!(:collection_item) { Fabricate(:collection_item, collection: collection, uri: 'https://example.com/featured_items/1') }
    let(:json) do
      {
        '@context' => 'https://www.w3.org/ns/activitystreams',
        'type' => 'Remove',
        'actor' => collection.account.uri,
        'target' => collection.uri,
        'object' => collection_item.uri,
      }
    end

    it 'removes the item' do
      expect { subject.perform }.to change(CollectionItem, :count).by(-1)
    end

    context 'when the collection belongs to someone else' do
      subject { described_class.new(json, Fabricate(:account, domain: 'example.com')) }

      it 'keeps the item' do
        expect { subject.perform }.to_not change(CollectionItem, :count)
      end
    end
  end
end
