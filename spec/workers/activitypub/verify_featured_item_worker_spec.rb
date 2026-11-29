# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActivityPub::VerifyFeaturedItemWorker do
  subject { described_class.new }

  let(:collection_item) { Fabricate(:unverified_remote_collection_item) }
  let(:approval_uri) { 'https://example.com/auth/1' }
  let(:stubbed_service) { instance_double(ActivityPub::VerifyFeaturedItemService) }

  before do
    allow(ActivityPub::VerifyFeaturedItemService).to receive(:new).and_return(stubbed_service)
  end

  it 'calls the service to verify the item' do
    allow(stubbed_service).to receive(:call)

    subject.perform(collection_item.id, approval_uri)

    expect(stubbed_service).to have_received(:call).with(collection_item, approval_uri, request_id: nil)
  end

  it 'gives up on unsalvageable errors' do
    allow(stubbed_service).to receive(:call).and_raise(Mastodon::UnexpectedResponseError.new(instance_double(HTTP::Response, code: 404, request: nil, uri: approval_uri)))

    expect { subject.perform(collection_item.id, approval_uri) }.to_not raise_error
  end

  it 'retries on temporary errors' do
    allow(stubbed_service).to receive(:call).and_raise(Mastodon::UnexpectedResponseError.new(instance_double(HTTP::Response, code: 503, request: nil, uri: approval_uri)))

    expect { subject.perform(collection_item.id, approval_uri) }.to raise_error(Mastodon::UnexpectedResponseError)
  end
end
