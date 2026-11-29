# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActivityPub::DeleteQuoteAuthorizationSerializer do
  subject { JSON.parse(ActiveModelSerializers::SerializableResource.new(quote, serializer: described_class, adapter: ActivityPub::Adapter, force_approval_id: true).to_json) }

  let(:status) { Fabricate(:status) }
  let(:quote) { Fabricate(:quote, quoted_status: status, state: :revoked) }

  it 'returns expected attributes' do
    expect(subject).to include(
      'actor' => ActivityPub::TagManager.instance.uri_for(status.account),
      'type' => 'Delete',
      'object' => a_hash_including(
        'type' => 'QuoteAuthorization',
        'id' => ActivityPub::TagManager.instance.approval_uri_for(quote, check_approval: false)
      )
    )
    expect(subject['id']).to eq "#{ActivityPub::TagManager.instance.approval_uri_for(quote, check_approval: false)}#delete"
  end
end
