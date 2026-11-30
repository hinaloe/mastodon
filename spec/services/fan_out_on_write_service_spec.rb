require 'rails_helper'

RSpec.describe FanOutOnWriteService, type: :service do
  let(:last_active_at) { Time.now.utc }

  let!(:alice) { Fabricate(:user, current_sign_in_at: last_active_at).account }
  let!(:bob)   { Fabricate(:user, current_sign_in_at: last_active_at, account_attributes: { username: 'bob' }).account }
  let!(:tom)   { Fabricate(:user, current_sign_in_at: last_active_at).account }

  subject { described_class.new }

  let(:status) { Fabricate(:status, account: alice, visibility: visibility, text: 'Hello @bob #hoge') }

  before do
    bob.follow!(alice)
    tom.follow!(alice)

    ProcessMentionsService.new.call(status)
    ProcessHashtagsService.new.call(status)

    allow(redis).to receive(:publish)

    subject.call(status)
  end

  def home_feed_of(account)
    HomeFeed.new(account).get(10).map(&:id)
  end

  context 'when status is public' do
    let(:visibility) { 'public' }

    it 'is added to the home feed of its author' do
      expect(home_feed_of(alice)).to include status.id
    end

    it 'is added to the home feed of a follower' do
      expect(home_feed_of(bob)).to include status.id
      expect(home_feed_of(tom)).to include status.id
    end

    it 'is broadcast to the hashtag stream' do
      expect(redis).to have_received(:publish).with('timeline:hashtag:hoge', anything)
      expect(redis).to have_received(:publish).with('timeline:hashtag:hoge:local', anything)
    end

    it 'is broadcast to the public stream' do
      expect(redis).to have_received(:publish).with('timeline:public', anything)
      expect(redis).to have_received(:publish).with('timeline:public:local', anything)
    end
  end

  context 'when status is limited' do
    let(:visibility) { 'limited' }

    it 'is added to the home feed of its author' do
      expect(home_feed_of(alice)).to include status.id
    end

    it 'is added to the home feed of the mentioned follower' do
      expect(home_feed_of(bob)).to include status.id
    end

    it 'is not added to the home feed of the other follower' do
      expect(home_feed_of(tom)).to_not include status.id
    end

    it 'is not broadcast publicly' do
      expect(redis).to_not have_received(:publish).with('timeline:hashtag:hoge', anything)
      expect(redis).to_not have_received(:publish).with('timeline:public', anything)
    end
  end

  context 'when status is private' do
    let(:visibility) { 'private' }

    it 'is added to the home feed of its author' do
      expect(home_feed_of(alice)).to include status.id
    end

    it 'is added to the home feed of a follower' do
      expect(home_feed_of(bob)).to include status.id
      expect(home_feed_of(tom)).to include status.id
    end

    it 'is not broadcast publicly' do
      expect(redis).to_not have_received(:publish).with('timeline:hashtag:hoge', anything)
      expect(redis).to_not have_received(:publish).with('timeline:public', anything)
    end
  end

  context 'when status is direct' do
    let(:visibility) { 'direct' }

    it 'is added to the home feed of its author' do
      expect(home_feed_of(alice)).to include status.id
    end

    it 'is added to the home feed of the mentioned follower' do
      expect(home_feed_of(bob)).to include status.id
    end

    it 'is not added to the home feed of the other follower' do
      expect(home_feed_of(tom)).to_not include status.id
    end

    it 'is not broadcast publicly' do
      expect(redis).to_not have_received(:publish).with('timeline:hashtag:hoge', anything)
      expect(redis).to_not have_received(:publish).with('timeline:public', anything)
    end
  end
end

RSpec.describe FanOutOnWriteService, type: :service do
  describe 'when the author of the boosted status is suspended' do
    let!(:alice) { Fabricate(:user).account }
    let!(:bob)   { Fabricate(:user).account }
    let(:remote) { Fabricate(:account, domain: 'example.com', suspended_at: Time.now.utc) }
    let(:original) { Fabricate(:status, account: remote, visibility: :public) }
    let(:reblog) { Fabricate(:status, account: alice, reblog: original) }

    before do
      bob.follow!(alice)
      allow(redis).to receive(:publish)
      described_class.new.call(reblog)
    end

    it 'does not add the boost to home feeds' do
      expect(HomeFeed.new(bob).get(10).map(&:id)).to_not include(reblog.id)
    end

    it 'does not publish to streams' do
      expect(redis).to_not have_received(:publish)
    end
  end
end

RSpec.describe FanOutOnWriteService, type: :service do
  describe 'distributing an update' do
    let(:status) { Fabricate(:status) }
    let(:booster) { Fabricate(:account) }

    before do
      Fabricate(:status, account: booster, reblog: status)
      allow(LocalNotificationWorker).to receive(:push_bulk)
    end

    it 'notifies the accounts who boosted the post' do
      described_class.new.call(status, update: true)

      expect(LocalNotificationWorker).to have_received(:push_bulk)
    end

    it 'does not notify them when asked not to' do
      described_class.new.call(status, update: true, skip_notifications: true)

      expect(LocalNotificationWorker).to_not have_received(:push_bulk)
    end
  end
end
