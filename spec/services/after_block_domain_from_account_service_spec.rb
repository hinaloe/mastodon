require 'rails_helper'

RSpec.describe AfterBlockDomainFromAccountService, type: :service do
  let!(:wolf) { Fabricate(:account, username: 'wolf', domain: 'evil.org', inbox_url: 'https://evil.org/inbox', protocol: :activitypub) }
  let!(:alice) { Fabricate(:account, username: 'alice') }

  subject { AfterBlockDomainFromAccountService.new }

  before do
    stub_jsonld_contexts!
    allow(ActivityPub::DeliveryWorker).to receive(:perform_async)
  end

  it 'purge followers from blocked domain' do
    wolf.follow!(alice)
    subject.call(alice, 'evil.org')
    expect(wolf.following?(alice)).to be false
  end

  it 'revokes the inclusions of the account in collections of the blocked domain' do
    alice.update!(feature_approval_policy: Account.feature_approval_policy_for('public'))
    collection_item = Fabricate(:collection_item, account: alice, collection: Fabricate(:remote_collection, account: wolf))
    other_collection_item = Fabricate(:collection_item, account: alice)

    alice.block_domain!('evil.org')
    subject.call(alice, 'evil.org')

    expect(collection_item.reload).to be_revoked
    expect(other_collection_item.reload).to be_accepted
  end

  it 'sends Reject->Follow to followers from blocked domain' do
    wolf.follow!(alice)
    subject.call(alice, 'evil.org')
    expect(ActivityPub::DeliveryWorker).to have_received(:perform_async).once
  end
end
