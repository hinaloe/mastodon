# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActivityPub::FeatureAuthorizationSerializer do
  subject { JSON.parse(ActiveModelSerializers::SerializableResource.new(collection_item, serializer: described_class, adapter: ActivityPub::Adapter).to_json) }

  let(:account) { Fabricate(:account) }
  let(:collection) { Fabricate(:remote_collection) }
  let(:collection_item) { Fabricate(:collection_item, collection:, account:) }

  it 'serializes to the expected json' do
    expect(subject).to include(
      'id' => ActivityPub::TagManager.instance.feature_authorization_uri_for(collection_item),
      'type' => 'FeatureAuthorization',
      'interactionTarget' => ActivityPub::TagManager.instance.uri_for(account),
      'interactingObject' => collection.uri
    )
    expect(subject['id']).to eq "#{ActivityPub::TagManager.instance.uri_for(account)}/feature_authorizations/#{collection_item.id}"
  end

  it 'defines the terms in its context' do
    extensions = subject['@context'].find { |item| item.is_a?(Hash) }
    expect(extensions.keys).to include('FeatureAuthorization', 'interactingObject', 'interactionTarget')
  end
end
