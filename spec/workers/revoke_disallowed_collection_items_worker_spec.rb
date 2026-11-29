# frozen_string_literal: true

require 'rails_helper'

RSpec.describe RevokeDisallowedCollectionItemsWorker do
  subject { described_class.new }

  let(:account) { Fabricate(:account, feature_approval_policy: Account.feature_approval_policy_for('followers')) }
  let(:follower_collection) { Fabricate(:remote_collection) }
  let(:other_collection) { Fabricate(:remote_collection) }
  let!(:follower_item) { Fabricate(:collection_item, collection: follower_collection, account:) }
  let!(:other_item) { Fabricate(:collection_item, collection: other_collection, account:) }
  let(:service) { instance_double(RevokeCollectionItemService) }

  before do
    follower_collection.account.follow!(account)
    allow(RevokeCollectionItemService).to receive(:new).and_return(service)
    allow(service).to receive(:call)
  end

  it 'revokes the inclusions the policy no longer allows' do
    subject.perform(account.id)

    expect(service).to have_received(:call).with(other_item)
    expect(service).to_not have_received(:call).with(follower_item)
  end

  it 'does nothing for unknown accounts' do
    expect(subject.perform(-1)).to be true
  end
end
