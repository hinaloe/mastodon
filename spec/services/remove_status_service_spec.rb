require 'rails_helper'

RSpec.describe RemoveStatusService, type: :service do
  subject { RemoveStatusService.new }

  let!(:alice)  { Fabricate(:account) }
  let!(:bob)    { Fabricate(:account, username: 'bob', domain: 'example.com') }
  let!(:jeff)   { Fabricate(:account) }
  let!(:hank)   { Fabricate(:account, username: 'hank', protocol: :activitypub, domain: 'example.com', inbox_url: 'http://example.com/inbox') }
  let!(:bill)   { Fabricate(:account, username: 'bill', protocol: :activitypub, domain: 'example2.com', inbox_url: 'http://example2.com/inbox') }

  before do
    stub_request(:post, 'http://example.com/inbox').to_return(status: 200)
    stub_request(:post, 'http://example2.com/inbox').to_return(status: 200)

    jeff.follow!(alice)
    hank.follow!(alice)
  end

  context 'when removed status is not a reblog' do
    before do
      @status = PostStatusService.new.call(alice, text: 'Hello @bob@example.com ThisIsASecret')
      FavouriteService.new.call(jeff, @status)
      Fabricate(:status, account: bill, reblog: @status, uri: 'hoge')
    end

    it 'removes status from author\'s home feed' do
      subject.call(@status)
      expect(HomeFeed.new(alice).get(10)).to_not include(@status.id)
    end

    it 'removes status from local follower\'s home feed' do
      subject.call(@status)
      expect(HomeFeed.new(jeff).get(10)).to_not include(@status.id)
    end

    it 'sends Delete activity to followers' do
      subject.call(@status)
      expect(a_request(:post, 'http://example.com/inbox').with(
        body: hash_including({
          'type' => 'Delete',
          'object' => {
            'type' => 'Tombstone',
            'id' => ActivityPub::TagManager.instance.uri_for(@status),
            'atomUri' => OStatus::TagManager.instance.uri_for(@status),
          },
        })
      )).to have_been_made.once
    end

    it 'sends Delete activity to rebloggers' do
      subject.call(@status)
      expect(a_request(:post, 'http://example2.com/inbox').with(
        body: hash_including({
          'type' => 'Delete',
          'object' => {
            'type' => 'Tombstone',
            'id' => ActivityPub::TagManager.instance.uri_for(@status),
            'atomUri' => OStatus::TagManager.instance.uri_for(@status),
          },
        })
      )).to have_been_made.once
    end

    it 'remove status from notifications' do
      expect { subject.call(@status) }.to change {
        Notification.where(activity_type: 'Favourite', from_account: jeff, account: alice).count
      }.from(1).to(0)
    end
  end

  context 'when removed status is a private self-reblog' do
    before do
      @original_status = Fabricate(:status, account: alice, text: 'Hello ThisIsASecret', visibility: :private)
      @status = ReblogService.new.call(alice, @original_status)
    end

    it 'sends Undo activity to followers' do
      subject.call(@status)
      expect(a_request(:post, 'http://example.com/inbox').with(
        body: hash_including({
          'type' => 'Undo',
          'object' => hash_including({
            'type' => 'Announce',
            'object' => ActivityPub::TagManager.instance.uri_for(@original_status),
          }),
        })
      )).to have_been_made.once
    end
  end

  context 'when removed status is public self-reblog' do
    before do
      @original_status = Fabricate(:status, account: alice, text: 'Hello ThisIsASecret', visibility: :public)
      @status = ReblogService.new.call(alice, @original_status)
    end

    it 'sends Undo activity to followers' do
      subject.call(@status)
      expect(a_request(:post, 'http://example.com/inbox').with(
        body: hash_including({
          'type' => 'Undo',
          'object' => hash_including({
            'type' => 'Announce',
            'object' => ActivityPub::TagManager.instance.uri_for(@original_status),
          }),
        })
      )).to have_been_made.once
    end
  end

  context 'when removed status is a remote post quoting a local post' do
    let!(:quoted_status) { Fabricate(:status, account: alice) }
    let!(:status) { Fabricate(:status, account: bill, uri: 'http://example2.com/statuses/1') }
    let!(:quote) { Fabricate(:quote, status: status, quoted_status: quoted_status, state: :accepted) }

    it 'removes the quote without sending anything' do
      subject.call(status)

      expect(Quote.exists?(quote.id)).to be false
      expect(a_request(:post, %r{/inbox})).to_not have_been_made
    end

    context 'when the post is not removed permanently' do
      it 'revokes the quote without sending anything' do
        subject.call(status, preserve: true)

        expect(quote.reload).to be_revoked
        expect(a_request(:post, %r{/inbox})).to_not have_been_made
      end
    end
  end

  context 'when removed status is a local post quoting a local post' do
    let!(:quoted_status) { Fabricate(:status, account: jeff) }
    let!(:status) { Fabricate(:status, account: alice) }
    let!(:quote) { Fabricate(:quote, status: status, quoted_status: quoted_status, state: :accepted) }

    it 'sends a Delete of the authorization' do
      subject.call(status)

      expect(Quote.exists?(quote.id)).to be false
      expect(a_request(:post, 'http://example.com/inbox').with(
        body: hash_including({
          'type' => 'Delete',
          'object' => hash_including({
            'type' => 'QuoteAuthorization',
            'interactingObject' => ActivityPub::TagManager.instance.uri_for(status),
          }),
        })
      )).to have_been_made.once
    end
  end

  context 'when removed status is a local post that has been quoted' do
    let!(:status) { Fabricate(:status, account: alice) }
    let!(:quoter) { Fabricate(:account, username: 'quoter', protocol: :activitypub, domain: 'quoter.example', inbox_url: 'http://quoter.example/inbox') }

    before do
      stub_request(:post, 'http://quoter.example/inbox').to_return(status: 200)
      Fabricate(:quote, status: Fabricate(:status, account: quoter, uri: 'http://quoter.example/statuses/1'), quoted_status: status, state: :accepted)
    end

    it 'sends the Delete activity to the quoting account' do
      subject.call(status)

      expect(a_request(:post, 'http://quoter.example/inbox').with(
        body: hash_including({
          'type' => 'Delete',
          'object' => hash_including({ 'type' => 'Tombstone', 'id' => ActivityPub::TagManager.instance.uri_for(status) }),
        })
      )).to have_been_made.once
    end
  end
end
