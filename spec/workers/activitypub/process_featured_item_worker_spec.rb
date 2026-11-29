# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActivityPub::ProcessFeaturedItemWorker do
  subject { described_class.new }

  let(:collection) { Fabricate(:remote_collection) }
  let(:object) { 'https://example.com/featured_items/1' }
  let(:stubbed_service) { instance_double(ActivityPub::ProcessFeaturedItemService, call: true) }

  before do
    allow(ActivityPub::ProcessFeaturedItemService).to receive(:new).and_return(stubbed_service)
  end

  it 'calls the service to process the item' do
    subject.perform(collection.id, object, 2, 'abc')

    expect(stubbed_service).to have_received(:call).with(collection, object, position: 2, request_id: 'abc')
  end

  it 'does nothing for collections which no longer exist' do
    expect(subject.perform(-1, object)).to be true
    expect(stubbed_service).to_not have_received(:call)
  end
end
