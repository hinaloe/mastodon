# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActivityPub::RefetchAndVerifyQuoteWorker do
  let(:worker) { described_class.new }
  let(:service) { instance_double(ActivityPub::VerifyQuoteService, call: true) }

  describe '#perform' do
    before { stub_service }

    let(:account) { Fabricate(:account, domain: 'example.com') }
    let(:status)  { Fabricate(:status, account: account) }
    let(:quote)   { Fabricate(:quote, status: status, quoted_status: nil) }
    let(:url) { 'https://example.com/quoted-status' }
    let(:approval_uri) { 'https://example.com/approval-uri' }

    it 'sends the status to the service' do
      worker.perform(quote.id, url, { 'approval_uri' => approval_uri })

      expect(service).to have_received(:call).with(quote, approval_uri, fetchable_quoted_uri: url, request_id: anything)
    end

    context 'with the old format' do
      it 'sends the status to the service' do
        worker.perform(quote.id, url)

        expect(service).to have_received(:call).with(quote, nil, fetchable_quoted_uri: url, request_id: anything)
      end
    end

    context 'when the state of the quote changes' do
      let(:service) { instance_double(ActivityPub::VerifyQuoteService) }

      before do
        allow(service).to receive(:call) { |quote, *| quote.accept! }
      end

      it 'distributes the quoting post without notifying of an edit' do
        Sidekiq::Testing.fake! do
          worker.perform(quote.id, url, { 'approval_uri' => approval_uri })

          expect(DistributionWorker).to have_enqueued_sidekiq_job(status.id, { 'update' => true, 'skip_notifications' => true })
        ensure
          Sidekiq::Worker.clear_all
        end
      end
    end

    context 'when the quoting post has been soft-deleted' do
      before { status.discard }

      it 'does not verify the quote' do
        expect(worker.perform(quote.id, url, { 'approval_uri' => approval_uri })).to be(true)

        expect(service).to_not have_received(:call)
      end
    end

    it 'returns nil for non-existent record' do
      result = worker.perform(123_123_123, url)

      expect(result).to be(true)
    end
  end

  def stub_service
    allow(ActivityPub::VerifyQuoteService)
      .to receive(:new)
      .and_return(service)
  end
end
