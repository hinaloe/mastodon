# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Collection do
  describe 'validations' do
    it 'requires a name, a URI and a number of items for remote collections' do
      collection = Fabricate.build(:remote_collection, name: '', uri: nil, original_number_of_items: nil)

      expect(collection).to_not be_valid
      expect(collection.errors.attribute_names).to include(:name, :uri, :original_number_of_items)
    end

    it 'limits the length of names and descriptions' do
      collection = Fabricate.build(:remote_collection, name: 'a' * (described_class::NAME_LENGTH_HARD_LIMIT + 1), description_html: 'a' * (described_class::DESCRIPTION_LENGTH_HARD_LIMIT + 1))

      expect(collection).to_not be_valid
      expect(collection.errors.attribute_names).to include(:name, :description_html)
    end

    it 'requires boolean flags' do
      collection = Fabricate.build(:remote_collection, sensitive: nil, discoverable: nil)

      expect(collection).to_not be_valid
      expect(collection.errors.attribute_names).to include(:sensitive, :discoverable)
    end
  end

  describe '#items_for' do
    subject { Fabricate(:remote_collection) }

    let!(:accepted_items) { Fabricate.times(2, :collection_item, collection: subject, state: :accepted) }
    let!(:pending_item) { Fabricate(:collection_item, collection: subject, state: :pending) }

    before do
      %i(rejected revoked).each do |state|
        Fabricate(:collection_item, collection: subject, state:)
      end
    end

    context 'when given no account' do
      it 'returns all accepted items' do
        expect(subject.items_for).to match_array(accepted_items)
      end
    end

    context 'when given an account' do
      let(:account) { Fabricate(:account) }

      before do
        account.block!(accepted_items.first.account)
      end

      it 'does not return items blocked by this account' do
        expect(subject.items_for(account)).to contain_exactly(accepted_items.last)
      end
    end

    context 'when given the owner of the collection' do
      let(:account) { subject.account }

      it 'returns accepted and pending items' do
        expect(subject.items_for(account)).to match_array(accepted_items + [pending_item])
      end
    end
  end

  describe '.preload_items_for' do
    let(:owner) { Fabricate(:account, domain: 'example.com') }
    let(:collections) { Fabricate.times(2, :remote_collection, account: owner) }
    let(:viewer) { Fabricate(:account) }

    before do
      collections.each do |collection|
        Fabricate(:collection_item, collection:, state: :accepted)
        Fabricate(:collection_item, collection:, state: :pending)
        Fabricate(:collection_item, collection:, state: :revoked)
      end
      viewer.block!(collections.first.collection_items.accepted.first.account)
    end

    [nil, :viewer, :owner].each do |who|
      it "loads the same items as `#items_for` for #{who || 'nobody'}" do
        account = { viewer:, owner: }[who]
        expected = Collection.where(id: collections.map(&:id)).order(:id).map { |collection| collection.items_for(account).to_a }

        preloaded = Collection.where(id: collections.map(&:id)).order(:id).to_a
        Collection.preload_items_for(preloaded, account)

        expect(preloaded.map { |collection| collection.items_for(account) }).to eq expected
      end
    end
  end

  describe '#tag_name=' do
    subject { Fabricate.build(:remote_collection) }

    it 'assigns an existing tag' do
      tag = Fabricate(:tag, name: 'people')
      subject.tag_name = '#people'

      expect(subject.tag).to eq tag
    end

    it 'creates missing tags' do
      expect { subject.tag_name = '#people' }.to change(Tag, :count).by(1)
      expect(subject.tag_name).to eq 'people'
    end

    it 'removes the tag when blank' do
      subject.tag_name = nil

      expect(subject.tag).to be_nil
    end
  end

  describe '#object_type' do
    it 'returns `:featured_collection`' do
      expect(subject.object_type).to eq :featured_collection
    end
  end

  describe '#destroy' do
    let(:collection) { Fabricate(:remote_collection) }

    before { Fabricate(:collection_item, collection: collection) }

    it 'removes the collection and its items' do
      expect { collection.destroy }
        .to change(described_class, :count).by(-1)
        .and change(CollectionItem, :count).by(-1)
    end
  end
end
