# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActivityPub::FetchAllRepliesService do
  subject { described_class.new }

  let(:status_uri) { 'https://example.com/statuses/1' }

  around do |example|
    Sidekiq::Testing.fake! do
      example.run
      Sidekiq::Worker.clear_all
    end
  end

  context 'when a page of the collection is on another server' do
    let(:collection) do
      {
        type: 'Collection',
        id: "#{status_uri}/replies",
        first: {
          type: 'CollectionPage',
          items: ['https://other.example/statuses/2'],
          next: 'https://attacker.example/page/2',
        },
      }.deep_stringify_keys
    end

    it 'does not fetch it, but queues the replies from the other pages' do
      uris, = subject.call(status_uri, collection, max_pages: 5)

      expect(uris).to eq ['https://other.example/statuses/2']
      expect(a_request(:get, 'https://attacker.example/page/2')).to_not have_been_made
      expect(FetchReplyWorker).to have_enqueued_sidekiq_job('https://other.example/statuses/2', anything)
    end
  end

  context 'when a later page cannot be fetched' do
    let(:collection) do
      {
        type: 'Collection',
        id: "#{status_uri}/replies",
        first: { type: 'CollectionPage', items: ['https://other.example/statuses/6'], next: "#{status_uri}/replies?page=2" },
      }.deep_stringify_keys
    end

    before do
      stub_request(:get, "#{status_uri}/replies?page=2").to_return(status: 500)
    end

    it 'keeps the replies of the pages it could read' do
      uris, = subject.call(status_uri, collection, max_pages: 5)
      expect(uris).to eq ['https://other.example/statuses/6']
    end
  end

  context 'when a reply is on a suspended server' do
    let(:collection) do
      { type: 'Collection', id: "#{status_uri}/replies", items: ['https://suspended.example/statuses/7', 'https://other.example/statuses/8'] }.deep_stringify_keys
    end

    before do
      Fabricate(:domain_block, domain: 'suspended.example', severity: :suspend)
    end

    it 'does not fetch it' do
      uris, = subject.call(status_uri, collection)
      expect(uris).to eq ['https://other.example/statuses/8']
    end
  end

  context 'when some replies are already known and were refreshed recently' do
    let(:account) { Fabricate(:account, domain: 'other.example') }
    let!(:known) { Fabricate(:status, account: account, uri: 'https://other.example/statuses/3', created_at: 1.hour.ago, fetched_replies_at: 1.minute.ago) }

    let(:collection) do
      { type: 'Collection', id: "#{status_uri}/replies", items: [known.uri, 'https://other.example/statuses/4'] }.deep_stringify_keys
    end

    it 'only queues the others' do
      uris, = subject.call(status_uri, collection)

      expect(uris).to eq ['https://other.example/statuses/4']
    end
  end
end
