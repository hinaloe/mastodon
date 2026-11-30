# frozen_string_literal: true

require 'rails_helper'

RSpec.describe RevokeCollectionItemService, type: :service do
  subject { described_class.new }

  let(:account) { Fabricate(:account) }
  let(:collection) { Fabricate(:remote_collection) }
  let(:collection_item) { Fabricate(:collection_item, collection:, account:, uri: 'https://example.com/featured_items/1') }
  let(:other_featured) { Fabricate(:account, domain: 'other.example.com', protocol: :activitypub, inbox_url: 'https://other.example.com/inbox') }

  before do
    Fabricate(:collection_item, collection:, account: other_featured, uri: 'https://example.com/featured_items/2', approval_uri: 'https://other.example.com/auth/1')
  end

  around do |example|
    Sidekiq::Testing.fake! { example.run }
  end

  it 'revokes the collection item' do
    expect { subject.call(collection_item) }
      .to change { collection_item.reload.state }.from('accepted').to('revoked')
  end

  it 'remembers the revocation apart from the item' do
    expect { subject.call(collection_item) }
      .to change { CollectionItemRevocation.revoked?(account, collection.uri) }.from(false).to(true)

    collection.destroy!
    expect(CollectionItemRevocation.revoked?(account, collection.uri)).to be true
  end

  it 'remembers a revocation only once' do
    subject.call(collection_item)

    expect { subject.call(collection_item) }.to_not change(CollectionItemRevocation, :count)
  end

  it 'sends a signed `Delete` of the authorization to the author of the collection only' do
    subject.call(collection_item)

    expect(ActivityPub::DeliveryWorker.jobs.map { |job| job['args'][1..2] }).to contain_exactly(
      [account.id, collection.account.inbox_url]
    )

    body = JSON.parse(ActivityPub::DeliveryWorker.jobs.first['args'][0])
    expect(body).to include(
      'type' => 'Delete',
      'actor' => ActivityPub::TagManager.instance.uri_for(account),
      'object' => a_hash_including(
        'type' => 'FeatureAuthorization',
        'id' => ActivityPub::TagManager.instance.feature_authorization_uri_for(collection_item)
      )
    )
    expect(body['signature']).to be_present
  end
end
