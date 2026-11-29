# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActivityPub::QuoteAuthorizationSerializer do
  subject { JSON.parse(ActiveModelSerializers::SerializableResource.new(quote, serializer: described_class, adapter: ActivityPub::Adapter).to_json) }

  let(:status) { Fabricate(:status) }
  let(:quote) { Fabricate(:quote, quoted_status: status, state: :accepted) }

  it 'returns expected attributes' do
    expect(subject).to include(
      'id' => ActivityPub::TagManager.instance.approval_uri_for(quote),
      'attributedTo' => ActivityPub::TagManager.instance.uri_for(status.account),
      'interactionTarget' => ActivityPub::TagManager.instance.uri_for(status),
      'interactingObject' => ActivityPub::TagManager.instance.uri_for(quote.status),
      'type' => 'QuoteAuthorization'
    )
  end

  it 'defines the FEP-044f terms' do
    expect(subject['@context']).to include(a_hash_including('QuoteAuthorization' => 'https://w3id.org/fep/044f#QuoteAuthorization', 'interactingObject' => anything, 'interactionTarget' => anything))
  end
end
