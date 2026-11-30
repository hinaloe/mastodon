# frozen_string_literal: true

require 'rails_helper'

describe UserSettingsDecorator do
  describe 'update' do
    let(:user) { Fabricate(:user) }
    let(:settings) { described_class.new(user) }

    it 'updates the user settings value for email notifications' do
      values = { 'notification_emails' => { 'follow' => '1' } }

      settings.update(values)
      expect(user.settings['notification_emails']['follow']).to eq true
    end

    it 'updates the user settings value for interactions' do
      values = { 'interactions' => { 'must_be_follower' => '0' } }

      settings.update(values)
      expect(user.settings['interactions']['must_be_follower']).to eq false
    end

    it 'updates the user settings value for privacy' do
      values = { 'setting_default_privacy' => 'public' }

      settings.update(values)
      expect(user.settings['default_privacy']).to eq 'public'
    end

    it 'updates the user settings value for sensitive' do
      values = { 'setting_default_sensitive' => '1' }

      settings.update(values)
      expect(user.settings['default_sensitive']).to eq true
    end

    it 'updates the user settings value for the quote policy' do
      values = { 'setting_default_quote_policy' => 'followers' }

      settings.update(values)
      expect(user.settings['default_quote_policy']).to eq 'followers'
    end

    it 'stores who can feature the account on the account and announces it' do
      allow(ActivityPub::UpdateDistributionWorker).to receive(:perform_async)

      settings.update('setting_feature_policy' => 'followers')

      expect(user.account.reload.feature_policy).to eq 'followers'
      expect(user.account.feature_approval_policy).to eq Account.feature_approval_policy_for('followers')
      expect(ActivityPub::UpdateDistributionWorker).to have_received(:perform_async).with(user.account_id)
    end

    it 'revokes the inclusions in collections the new feature policy no longer allows' do
      allow(RevokeDisallowedCollectionItemsWorker).to receive(:perform_async)
      user.account.update!(discoverable: true)

      settings.update('setting_feature_policy' => 'nobody')

      expect(RevokeDisallowedCollectionItemsWorker).to have_received(:perform_async).with(user.account_id)
    end

    it 'keeps an explicit choice matching the policy derived from the profile settings' do
      user.account.update!(discoverable: false)

      settings.update('setting_feature_policy' => 'nobody')
      user.account.reload.update!(discoverable: true)

      expect(user.reload.setting_feature_policy).to eq 'nobody'
      expect(user.account.feature_policy).to eq 'nobody'
    end

    it 'follows the profile settings again when chosen' do
      allow(ActivityPub::UpdateDistributionWorker).to receive(:perform_async)
      user.account.update!(discoverable: true, feature_approval_policy: Account.feature_approval_policy_for('nobody'))

      settings.update('setting_feature_policy' => 'profile')

      expect(user.account.reload.feature_approval_policy).to eq 0
      expect(user.account.feature_policy).to eq 'public'
      expect(ActivityPub::UpdateDistributionWorker).to have_received(:perform_async).with(user.account_id)
    end

    it 'does nothing when the preference is not changed' do
      allow(ActivityPub::UpdateDistributionWorker).to receive(:perform_async)

      settings.update('setting_feature_policy' => 'profile')

      expect(user.account.reload.feature_approval_policy).to eq 0
      expect(ActivityPub::UpdateDistributionWorker).to_not have_received(:perform_async)
    end

    it 'ignores unknown feature policies' do
      settings.update('setting_feature_policy' => 'everyone')

      expect(user.account.reload.feature_approval_policy).to eq 0
    end

    it 'ignores unknown quote policies' do
      values = { 'setting_default_quote_policy' => 'everyone' }

      settings.update(values)
      expect(user.settings['default_quote_policy']).to eq 'public'
    end

    it 'updates the user settings value for unfollow modal' do
      values = { 'setting_unfollow_modal' => '0' }

      settings.update(values)
      expect(user.settings['unfollow_modal']).to eq false
    end

    it 'updates the user settings value for boost modal' do
      values = { 'setting_boost_modal' => '1' }

      settings.update(values)
      expect(user.settings['boost_modal']).to eq true
    end

    it 'updates the user settings value for delete toot modal' do
      values = { 'setting_delete_modal' => '0' }

      settings.update(values)
      expect(user.settings['delete_modal']).to eq false
    end

    it 'updates the user settings value for gif auto play' do
      values = { 'setting_auto_play_gif' => '0' }

      settings.update(values)
      expect(user.settings['auto_play_gif']).to eq false
    end

    it 'updates the user settings value for system font in UI' do
      values = { 'setting_system_font_ui' => '0' }

      settings.update(values)
      expect(user.settings['system_font_ui']).to eq false
    end

    it 'decoerces setting values before applying' do
      values = {
        'setting_delete_modal' => 'false',
        'setting_boost_modal' => 'true',
      }

      settings.update(values)
      expect(user.settings['delete_modal']).to eq false
      expect(user.settings['boost_modal']).to eq true
    end
  end
end
