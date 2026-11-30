# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActivityPub::QuoteRequestWorker do
  subject { described_class.new }

  let(:quoted_account) { Fabricate(:account, inbox_url: 'http://example.com', domain: 'example.com', uri: 'http://example.com/users/alice') }
  let(:quoted_status) { Fabricate(:status, account: quoted_account, uri: 'http://example.com/statuses/1') }
  let(:status) { Fabricate(:status, text: 'foo') }
  let(:quote) { Fabricate(:quote, status: status, quoted_status: quoted_status) }

  before do
    allow(ActivityPub::DeliveryWorker).to receive(:push_bulk)
  end

  describe '#perform' do
    it 'sends the expected QuoteRequest activity to the quoted account' do
      payloads = []
      allow(ActivityPub::DeliveryWorker).to receive(:push_bulk) do |inboxes, &block|
        payloads.concat(inboxes.map { |inbox| block.call(inbox) })
      end

      subject.perform(quote.id)

      expect(payloads.size).to eq 1

      json, account_id, inbox_url = payloads.first
      expect(account_id).to eq quote.account_id
      expect(inbox_url).to eq 'http://example.com'
      expect(Oj.load(json)).to include(
        'id' => quote.activity_uri,
        'type' => 'QuoteRequest',
        'actor' => ActivityPub::TagManager.instance.uri_for(quote.account),
        'object' => 'http://example.com/statuses/1',
        'instrument' => a_hash_including('id' => ActivityPub::TagManager.instance.uri_for(status), 'type' => 'Note')
      )
    end

    it 'does not send anything once the quote has been answered' do
      quote.update!(state: :rejected)

      subject.perform(quote.id)

      expect(ActivityPub::DeliveryWorker).to_not have_received(:push_bulk)
    end

    it 'does nothing when the quote does not exist' do
      expect(subject.perform(-1)).to be true
    end
  end
end
