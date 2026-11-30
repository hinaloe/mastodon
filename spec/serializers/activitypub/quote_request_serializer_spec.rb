# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActivityPub::QuoteRequestSerializer do
  subject { JSON.parse(ActiveModelSerializers::SerializableResource.new(quote, serializer: described_class, adapter: ActivityPub::Adapter).to_json) }

  let(:tag_manager) { ActivityPub::TagManager.instance }
  let(:quote) { Fabricate(:quote, activity_uri: 'https://example.com/quote_requests/1') }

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

  context 'with a local quoting post and post inlining' do
    subject { JSON.parse(ActiveModelSerializers::SerializableResource.new(quote, serializer: described_class, adapter: ActivityPub::Adapter, allow_post_inlining: true).to_json) }

    let(:quoted_status) { Fabricate(:status, account: Fabricate(:account, domain: 'example.com', uri: 'https://example.com/users/alice'), uri: 'https://example.com/statuses/1') }
    let(:quote) { Fabricate(:quote, status: Fabricate(:status, text: 'Quoting this'), quoted_status: quoted_status) }

    it 'inlines the quoting post' do
      expect(subject).to include({
        'id' => quote.activity_uri,
        'type' => 'QuoteRequest',
        'object' => 'https://example.com/statuses/1',
        'instrument' => a_hash_including(
          'id' => tag_manager.uri_for(quote.status),
          'type' => 'Note',
          'quote' => 'https://example.com/statuses/1'
        ),
      })
    end
  end

  context 'with a remote quoting post and post inlining' do
    subject { JSON.parse(ActiveModelSerializers::SerializableResource.new(quote, serializer: described_class, adapter: ActivityPub::Adapter, allow_post_inlining: true).to_json) }

    let(:remote_account) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/users/bob') }
    let(:quote) { Fabricate(:quote, status: Fabricate(:status, account: remote_account, uri: 'https://example.com/statuses/2'), quoted_status: Fabricate(:status)) }

    it 'does not inline the quoting post' do
      expect(subject['instrument']).to eq tag_manager.uri_for(quote.status)
    end
  end
end
