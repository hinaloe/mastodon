require 'rails_helper'

RSpec.describe BlockService, type: :service do
  let(:sender) { Fabricate(:account, username: 'alice') }

  subject { BlockService.new }

  describe 'local' do
    let(:bob) { Fabricate(:account, username: 'bob') }

    before do
      subject.call(sender, bob)
    end

    it 'creates a blocking relation' do
      expect(sender.blocking?(bob)).to be true
    end
  end

  describe 'remote ActivityPub' do
    let(:bob) { Fabricate(:account, username: 'bob', protocol: :activitypub, domain: 'example.com', inbox_url: 'http://example.com/inbox') }

    before do
      stub_request(:post, 'http://example.com/inbox').to_return(status: 200)
      subject.call(sender, bob)
    end

    it 'creates a blocking relation' do
      expect(sender.blocking?(bob)).to be true
    end

    it 'sends a block activity' do
      expect(a_request(:post, 'http://example.com/inbox')).to have_been_made.once
    end
  end

  describe 'when the blocked account features the blocker in a collection' do
    let(:bob) { Fabricate(:account, username: 'bob', protocol: :activitypub, domain: 'example.com', uri: 'https://example.com/users/bob', inbox_url: 'https://example.com/inbox') }
    let(:collection) { Fabricate(:remote_collection, account: bob) }
    let!(:collection_item) { Fabricate(:collection_item, collection: collection, account: sender) }

    before do
      stub_request(:post, 'https://example.com/inbox').to_return(status: 200)
    end

    it 'revokes the consent of the blocker and tells the blocked account' do
      subject.call(sender, bob)

      expect(collection_item.reload).to be_revoked
      expect(a_request(:post, 'https://example.com/inbox').with { |req| JSON.parse(req.body)['type'] == 'Delete' }).to have_been_made.once
    end
  end
end
