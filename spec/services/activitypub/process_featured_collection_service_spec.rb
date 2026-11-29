# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActivityPub::ProcessFeaturedCollectionService do
  subject { described_class.new }

  let(:account) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/actor/1') }
  let(:summary) { '<p>A list of remote actors you should follow.</p>' }
  let(:attributed_to) { account.uri }
  let(:base_json) do
    {
      '@context' => 'https://www.w3.org/ns/activitystreams',
      'id' => 'https://example.com/featured_collections/1',
      'type' => 'FeaturedCollection',
      'attributedTo' => attributed_to,
      'name' => 'Good people from other servers',
      'sensitive' => false,
      'discoverable' => true,
      'url' => 'https://example.com/c/1',
      'topic' => {
        'type' => 'Hashtag',
        'name' => '#people',
      },
      'published' => '2026-03-09T15:19:25Z',
      'totalItems' => 2,
      'orderedItems' => [
        'https://example.com/featured_items/1',
        'https://example.com/featured_items/2',
      ],
    }
  end
  let(:featured_collection_json) { base_json.merge('summary' => summary) }

  around do |example|
    Sidekiq::Testing.fake! { example.run }
  end

  context "when the collection's URI does not match the account's" do
    let(:non_matching_account) { Fabricate(:account, domain: 'other.example.com', uri: 'https://other.example.com/actor/1') }

    it 'does not create a collection and returns `nil`' do
      expect do
        expect(subject.call(non_matching_account, featured_collection_json)).to be_nil
      end.to_not change(Collection, :count)
    end
  end

  context 'when `totalItems` does not fit in the database' do
    it 'stores the largest number it can' do
      collection = subject.call(account, featured_collection_json.merge('totalItems' => 2**40))

      expect(collection.original_number_of_items).to eq((2**31) - 1)
    end

    it 'stores 0 for negative numbers' do
      collection = subject.call(account, featured_collection_json.merge('totalItems' => -1))

      expect(collection.original_number_of_items).to eq 0
    end
  end

  context 'when `attributedTo` does not match the given account' do
    let(:attributed_to) { 'https://example.com/random/account' }

    it 'does not create a collection and returns nil' do
      expect do
        expect(subject.call(account, featured_collection_json)).to be_nil
      end.to_not change(Collection, :count)
    end
  end

  context 'when the account is suspended' do
    before { account.suspend! }

    it 'does not create a collection' do
      expect { subject.call(account, featured_collection_json) }.to_not change(Collection, :count)
    end
  end

  context 'when URIs match up' do
    it 'creates a collection and queues jobs to handle its items' do
      expect { subject.call(account, featured_collection_json) }.to change(account.collections, :count).by(1)

      new_collection = account.collections.last
      expect(new_collection.uri).to eq 'https://example.com/featured_collections/1'
      expect(new_collection.name).to eq 'Good people from other servers'
      expect(new_collection.description_html).to eq '<p>A list of remote actors you should follow.</p>'
      expect(new_collection.sensitive).to be false
      expect(new_collection.discoverable).to be true
      expect(new_collection.url).to eq 'https://example.com/c/1'
      expect(new_collection.tag_name).to eq 'people'

      expect(ActivityPub::ProcessFeaturedItemWorker).to have_enqueued_sidekiq_job(new_collection.id, 'https://example.com/featured_items/1', 1, nil)
      expect(ActivityPub::ProcessFeaturedItemWorker).to have_enqueued_sidekiq_job(new_collection.id, 'https://example.com/featured_items/2', 2, nil)
    end
  end

  context 'when the json includes a summary map' do
    let(:featured_collection_json) do
      base_json.merge({
        'summaryMap' => {
          'en' => summary,
        },
      })
    end

    it 'sets language and summary correctly' do
      expect { subject.call(account, featured_collection_json) }.to change(account.collections, :count).by(1)

      new_collection = account.collections.last
      expect(new_collection.language).to eq 'en'
      expect(new_collection.description_html).to eq '<p>A list of remote actors you should follow.</p>'
    end
  end

  context 'when the json does not include a `url`' do
    let(:featured_collection_json) do
      base_json.except('url')
    end

    it 'uses the `id` instead' do
      subject.call(account, featured_collection_json)

      expect(Collection.last.url).to eq 'https://example.com/featured_collections/1'
    end
  end

  context 'when the json lacks flags or has malformed values' do
    let(:featured_collection_json) do
      base_json.except('sensitive', 'discoverable').merge('topic' => 'people', 'summaryMap' => 'nope')
    end

    it 'still stores the collection' do
      expect { subject.call(account, featured_collection_json) }.to change(account.collections, :count).by(1)

      new_collection = account.collections.last
      expect(new_collection.sensitive).to be false
      expect(new_collection.discoverable).to be false
      expect(new_collection.tag).to be_nil
    end
  end

  context 'when the collection already exists' do
    let(:collection) { Fabricate(:remote_collection, account:, uri: base_json['id'], name: 'placeholder') }
    let(:local_account) { Fabricate(:account) }

    before do
      Fabricate(:collection_item, collection:, account: Fabricate(:account, domain: 'example.com'), uri: 'https://example.com/featured_items/1', approval_uri: 'https://example.com/auth/1')
      Fabricate(:collection_item, collection:, account: Fabricate(:account, domain: 'example.com'), uri: 'https://example.com/featured_items/3', approval_uri: 'https://example.com/auth/3')
      # The consent of a local account the collection did not add yet
      Fabricate(:collection_item, collection:, account: local_account, uri: nil)
    end

    it 'updates the existing collection, removes the item that no longer exists and queues a jobs to fetch the other items' do
      expect { subject.call(account, featured_collection_json) }
        .to change(collection.collection_items, :count).by(-1)

      expect(collection.reload.name).to eq 'Good people from other servers'
      expect(ActivityPub::ProcessFeaturedItemWorker.jobs.size).to eq 2
    end

    context 'when the updated collection no longer contains any items' do
      let(:featured_collection_json) do
        base_json.merge({
          'summary' => summary,
          'totalItems' => 0,
          'orderedItems' => nil,
        })
      end

      it 'removes all items, but keeps the consent of local accounts' do
        expect { subject.call(account, featured_collection_json) }
          .to change(collection.collection_items, :count).by(-2)

        expect(collection.collection_items.pluck(:account_id)).to eq [local_account.id]
      end
    end
  end
end
