# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActivityPub::AcceptQuoteRequestSerializer do
  subject { JSON.parse(ActiveModelSerializers::SerializableResource.new(record, serializer: described_class, adapter: ActivityPub::Adapter).to_json) }

  let(:record) { Fabricate(:quote, state: :accepted, activity_uri: 'https://example.com/quote_requests/1') }

  it 'returns expected attributes' do
    expect(subject).to include(
      'actor' => ActivityPub::TagManager.instance.uri_for(record.quoted_account),
      'id' => "#{ActivityPub::TagManager.instance.uri_for(record.quoted_account)}#accepts/quote_requests/#{record.id}",
      'result' => ActivityPub::TagManager.instance.approval_uri_for(record),
      'object' => a_hash_including(
        'id' => 'https://example.com/quote_requests/1',
        'type' => 'QuoteRequest',
        'instrument' => ActivityPub::TagManager.instance.uri_for(record.status),
        'object' => ActivityPub::TagManager.instance.uri_for(record.quoted_status)
      ),
      'type' => 'Accept'
    )
  end
end
