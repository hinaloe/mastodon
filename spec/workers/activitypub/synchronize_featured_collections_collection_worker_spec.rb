# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActivityPub::SynchronizeFeaturedCollectionsCollectionWorker do
  subject { described_class.new }

  let(:account) { Fabricate(:account, domain: 'example.com') }
  let(:stubbed_service) { instance_double(ActivityPub::FetchFeaturedCollectionsCollectionService, call: true) }

  before do
    allow(ActivityPub::FetchFeaturedCollectionsCollectionService).to receive(:new).and_return(stubbed_service)
  end

  it 'fetches the featured collections of the account' do
    subject.perform(account.id, 'abc')

    expect(stubbed_service).to have_received(:call).with(account, request_id: 'abc')
  end

  it 'does nothing for accounts which no longer exist' do
    expect(subject.perform(-1)).to be true
  end
end
