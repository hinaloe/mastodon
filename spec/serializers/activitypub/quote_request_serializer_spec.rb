# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActivityPub::QuoteRequestSerializer do
  subject { JSON.parse(ActiveModelSerializers::SerializableResource.new(quote, serializer: described_class, adapter: ActivityPub::Adapter).to_json) }

  let(:tag_manager) { ActivityPub::TagManager.instance }
  let(:quote) { Fabricate(:quote, activity_uri: 'https://example.com/quote_requests/1') }

  # Unlike upstream, the instrument is never inlined, as only requests from
  # other servers are serialized
  it 'serializes to the expected json' do
    expect(subject).to include({
      'id' => quote.activity_uri,
      'type' => 'QuoteRequest',
      'actor' => tag_manager.uri_for(quote.account),
      'instrument' => tag_manager.uri_for(quote.status),
      'object' => tag_manager.uri_for(quote.quoted_status),
    })

    expect(subject).to_not have_key('published')
    expect(subject).to_not have_key('to')
    expect(subject).to_not have_key('cc')
    expect(subject).to_not have_key('target')
  end
end
