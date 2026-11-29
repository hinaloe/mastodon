# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'ActivityPub answers to feature requests' do
  let(:account) { Fabricate(:account) }
  let(:collection) { Fabricate(:remote_collection) }
  let(:collection_item) { Fabricate(:collection_item, collection:, account:, activity_uri: 'https://example.com/feature_requests/1') }

  def serialize(record, serializer, **options)
    JSON.parse(ActiveModelSerializers::SerializableResource.new(record, serializer: serializer, adapter: ActivityPub::Adapter, **options).to_json)
  end

  describe ActivityPub::AcceptFeatureRequestSerializer do
    it 'serializes to the expected json' do
      expect(serialize(collection_item, described_class)).to include(
        'id' => "#{ActivityPub::TagManager.instance.uri_for(account)}#accepts/feature_requests/#{collection_item.id}",
        'type' => 'Accept',
        'actor' => ActivityPub::TagManager.instance.uri_for(account),
        'to' => collection.account.uri,
        'object' => 'https://example.com/feature_requests/1',
        'result' => ActivityPub::TagManager.instance.feature_authorization_uri_for(collection_item)
      )
    end

    it 'answers the given request' do
      expect(serialize(collection_item, described_class, activity_uri: 'https://example.com/feature_requests/2')['object']).to eq 'https://example.com/feature_requests/2'
    end
  end

  describe ActivityPub::RejectFeatureRequestSerializer do
    it 'serializes to the expected json' do
      expect(serialize(collection_item, described_class)).to include(
        'id' => "#{ActivityPub::TagManager.instance.uri_for(account)}#rejects/feature_requests/#{collection_item.id}",
        'type' => 'Reject',
        'actor' => ActivityPub::TagManager.instance.uri_for(account),
        'to' => collection.account.uri,
        'object' => 'https://example.com/feature_requests/1'
      )
    end

    it 'gives unique ids to requests without record' do
      item = CollectionItem.new(collection:, account:, state: :rejected)
      ids = Array.new(2) { serialize(item, described_class, activity_uri: 'https://example.com/feature_requests/3')['id'] }

      expect(ids.uniq.size).to eq 2
    end
  end

  describe ActivityPub::DeleteFeatureAuthorizationSerializer do
    it 'serializes to the expected json' do
      expect(serialize(collection_item, described_class)).to include(
        'id' => "#{ActivityPub::TagManager.instance.feature_authorization_uri_for(collection_item)}#delete",
        'type' => 'Delete',
        'actor' => ActivityPub::TagManager.instance.uri_for(account),
        'to' => ['https://www.w3.org/ns/activitystreams#Public'],
        'object' => a_hash_including(
          'id' => ActivityPub::TagManager.instance.feature_authorization_uri_for(collection_item),
          'type' => 'FeatureAuthorization'
        )
      )
    end
  end
end
