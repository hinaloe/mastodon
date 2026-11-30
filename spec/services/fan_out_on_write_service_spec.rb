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

RSpec.describe FanOutOnWriteService, 'quote notifications', type: :service do
  let(:quoted_account) { Fabricate(:user).account }
  let(:quoter) { Fabricate(:user).account }
  let(:quoted_status) { Fabricate(:status, account: quoted_account, quote_approval_policy: InteractionPolicy::POLICY_FLAGS[:public] << 16) }
  let(:status) { Fabricate(:status, account: quoter, text: 'Quoting') }

  def notifications_of(account, type)
    Notification.where(account: account, type: type)
  end

  context 'when the quote of a local post is accepted' do
    before { Fabricate(:quote, status: status, quoted_status: quoted_status, state: :accepted) }

    it 'notifies the quoted account once' do
      described_class.new.call(status)
      described_class.new.call(status, update: true)

      expect(notifications_of(quoted_account, 'quote').count).to eq 1
      expect(notifications_of(quoted_account, 'quote').first).to have_attributes(from_account_id: quoter.id, target_status: status)
    end

    it 'does not notify when asked not to' do
      described_class.new.call(status, update: true, skip_notifications: true)

      expect(notifications_of(quoted_account, 'quote')).to be_empty
    end

    it 'does not notify the quoted account when it blocks the quoter' do
      quoted_account.block!(quoter)

      described_class.new.call(status)

      expect(notifications_of(quoted_account, 'quote')).to be_empty
    end
  end

  context 'when the quote is not accepted' do
    before { Fabricate(:quote, status: status, quoted_status: quoted_status, state: :rejected) }

    it 'does not notify the quoted account' do
      described_class.new.call(status)

      expect(notifications_of(quoted_account, 'quote')).to be_empty
    end
  end

  context 'when a quoted post is edited' do
    let(:pending_quoter) { Fabricate(:user).account }
    let(:remote_quoter) { Fabricate(:account, domain: 'example.com') }

    before do
      Fabricate(:quote, status: status, quoted_status: quoted_status, state: :accepted)
      Fabricate(:quote, status: Fabricate(:status, account: pending_quoter), quoted_status: quoted_status, state: :pending)
      Fabricate(:quote, status: Fabricate(:status, account: remote_quoter), quoted_status: quoted_status, state: :accepted)
    end

    it 'notifies the local accounts whose quote was accepted, on behalf of the author of the edited post' do
      described_class.new.call(quoted_status, update: true)

      notification = notifications_of(quoter, 'quoted_update').first
      expect(notification).to have_attributes(from_account_id: quoted_account.id, target_status: status)
      expect(notifications_of(pending_quoter, 'quoted_update')).to be_empty
    end

    it 'keeps only the latest notification of edits' do
      described_class.new.call(quoted_status, update: true)
      described_class.new.call(quoted_status, update: true)

      expect(notifications_of(quoter, 'quoted_update').count).to eq 1
    end

    it 'does not notify when asked not to' do
      described_class.new.call(quoted_status, update: true, skip_notifications: true)

      expect(notifications_of(quoter, 'quoted_update')).to be_empty
    end
  end
end
