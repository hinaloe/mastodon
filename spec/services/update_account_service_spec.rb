require 'rails_helper'

RSpec.describe UpdateAccountService, type: :service do
  subject { UpdateAccountService.new }

  describe 'switching form locked to unlocked accounts' do
    let(:account) { Fabricate(:account, locked: true) }
    let(:alice)   { Fabricate(:account) }
    let(:bob)     { Fabricate(:account) }
    let(:eve)     { Fabricate(:account) }

    before do
      bob.touch(:silenced_at)
      account.mute!(eve)

      FollowService.new.call(alice, account)
      FollowService.new.call(bob, account)
      FollowService.new.call(eve, account)

      subject.call(account, { locked: false })
    end

    it 'auto-accepts pending follow requests' do
      expect(alice.following?(account)).to be true
      expect(alice.requested?(account)).to be false
    end

    it 'does not auto-accept pending follow requests from silenced users' do
      expect(bob.following?(account)).to be false
      expect(bob.requested?(account)).to be true
    end

    it 'auto-accepts pending follow requests from muted users so as to not leak mute' do
      expect(eve.following?(account)).to be true
      expect(eve.requested?(account)).to be false
    end
  end

  describe 'changing the settings feature policies are derived from' do
    let(:account) { Fabricate(:account, discoverable: true) }

    before do
      allow(RevokeDisallowedCollectionItemsWorker).to receive(:perform_async)
    end

    it 'revokes the inclusions in collections no longer allowed' do
      subject.call(account, { discoverable: false })

      expect(RevokeDisallowedCollectionItemsWorker).to have_received(:perform_async).with(account.id)
    end

    it 'does not check them when they do not change' do
      subject.call(account, { display_name: 'Alice' })

      expect(RevokeDisallowedCollectionItemsWorker).to_not have_received(:perform_async)
    end
  end
end
