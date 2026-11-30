# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActivityPub::RejectQuoteRequestSerializer do
  subject { JSON.parse(ActiveModelSerializers::SerializableResource.new(quote, serializer: described_class, adapter: ActivityPub::Adapter).to_json) }

  let(:tag_manager) { ActivityPub::TagManager.instance }
  let(:quote) { Fabricate(:quote, activity_uri: 'https://example.com/quote_requests/1') }

  it 'serializes to the expected json' do
    expect(subject).to include({
      'id' => "#{tag_manager.uri_for(quote.quoted_account)}#rejects/quote_requests/#{quote.id}",
      'type' => 'Reject',
      'actor' => tag_manager.uri_for(quote.quoted_account),
      'object' => a_hash_including({
        'id' => quote.activity_uri,
        'type' => 'QuoteRequest',
      }),
    })

    expect(subject).to_not have_key('published')
    expect(subject).to_not have_key('to')
    expect(subject).to_not have_key('cc')
    expect(subject).to_not have_key('target')
    expect(subject).to_not have_key('result')
  end

  context 'with a quote that has not been recorded' do
    let(:requester) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/actor') }
    let(:quoted_status) { Fabricate(:status) }
    let(:quote) { Quote.new(quoted_status: quoted_status, quoted_account: quoted_status.account, status: Status.new(account: requester, uri: 'https://example.com/statuses/1'), account: requester, activity_uri: 'https://example.com/quote_requests/1') }

    it 'still has a unique id' do
      other = JSON.parse(ActiveModelSerializers::SerializableResource.new(quote, serializer: described_class, adapter: ActivityPub::Adapter).to_json)

      expect(subject['id']).to start_with "#{tag_manager.uri_for(quote.quoted_account)}#rejects/quote_requests/"
      expect(subject['id']).to_not eq other['id']
      expect(subject['object']['instrument']).to eq 'https://example.com/statuses/1'
    end
  end
end
