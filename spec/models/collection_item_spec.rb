# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CollectionItem do
  describe 'validations' do
    it 'requires an account once accepted' do
      item = Fabricate.build(:collection_item, account: nil, object_uri: 'https://example.com/users/1', state: :accepted)

      expect(item).to_not be_valid
      expect(item.errors.attribute_names).to include(:account)
    end

    it 'requires a positive position' do
      item = Fabricate.build(:collection_item, position: 0)

      expect(item).to_not be_valid
      expect(item.errors.attribute_names).to include(:position)
    end

    context 'when the collection is remote' do
      let(:collection) { Fabricate(:remote_collection) }

      it 'requires a URI and an approval URI for accepted remote accounts' do
        item = Fabricate.build(:collection_item, collection: collection, account: Fabricate(:account, domain: 'example.com'), uri: nil, approval_uri: nil)

        expect(item).to_not be_valid
        expect(item.errors.attribute_names).to include(:uri, :approval_uri)
      end

      it 'does not require them for local accounts, whose consent is stored here' do
        item = Fabricate.build(:collection_item, collection: collection, account: Fabricate(:account), uri: nil, approval_uri: nil)

        expect(item).to be_valid
      end

      it 'requires the URI of the featured object without an account' do
        item = Fabricate.build(:unverified_remote_collection_item, collection: collection, object_uri: nil)

        expect(item).to_not be_valid
        expect(item.errors.attribute_names).to include(:object_uri)
      end

      it 'allows several items without account' do
        Fabricate(:unverified_remote_collection_item, collection: collection)

        expect(Fabricate.build(:unverified_remote_collection_item, collection: collection.reload)).to be_valid
      end

      it 'does not feature the same account twice' do
        account = Fabricate(:account)
        Fabricate(:collection_item, collection: collection, account: account)

        expect(Fabricate.build(:collection_item, collection: collection, account: account)).to_not be_valid
      end
    end
  end

  describe 'creation' do
    let(:collection) { Fabricate(:remote_collection) }
    let(:other_collection) { Fabricate(:remote_collection) }
    let(:account) { Fabricate(:account) }
    let(:other_account) { Fabricate(:account) }

    it 'automatically sets the `position` if absent' do
      first_item = collection.collection_items.create!(account:, state: :accepted)
      second_item = collection.collection_items.create!(account: other_account, state: :accepted)
      unrelated_item = other_collection.collection_items.create!(account:, state: :accepted)
      custom_item = other_collection.collection_items.create!(account: other_account, state: :accepted, position: 7)

      expect(first_item.position).to eq 1
      expect(second_item.position).to eq 2
      expect(unrelated_item.position).to eq 1
      expect(custom_item.position).to eq 7
    end

    it 'counts the items of the collection' do
      expect { collection.collection_items.create!(account:, state: :accepted) }
        .to change { collection.reload.item_count }.from(0).to(1)
    end

    it 'uses identifiers which are hard to guess' do
      item = collection.collection_items.create!(account:, state: :accepted)

      expect(item.id).to be > 2**32
    end
  end
end
