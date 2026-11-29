# frozen_string_literal: true

require 'rails_helper'

# GHSA-57hq-95w6-v4fc (CVE-2026-32700): with reconfirmable, Devise before
# 5.0.3 skipped writing unconfirmed_email when it did not change, so two
# concurrent email changes could pair one request's token with the other's
# address. Devise 5.0.3 and later always write it; this guards against a
# downgrade or an override of the Devise callback.
RSpec.describe User, type: :model do
  describe 'changing the email address' do
    let(:user) { Fabricate(:user, email: 'owner@example.com') }

    def update_statements
      statements = []
      callback = ->(*, payload) { statements << payload[:sql] if payload[:sql].start_with?('UPDATE "users"') }
      ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') { yield }
      statements
    end

    it 'postpones the change until confirmation' do
      user.update!(email: 'new@example.com')

      expect(user.reload.email).to eq 'owner@example.com'
      expect(user.unconfirmed_email).to eq 'new@example.com'
      expect(user.confirmation_token).to be_present
    end

    it 'writes unconfirmed_email together with the token even when the requested address is already pending' do
      user.update!(email: 'new@example.com')
      user.reload

      statements = update_statements { user.update!(email: 'new@example.com') }

      expect(statements.size).to eq 1
      expect(statements.first).to include('"unconfirmed_email"', '"confirmation_token"')
    end

    it 'keeps the token and the pending address of the last request together' do
      user.update!(email: 'attacker@example.com')

      first  = User.find(user.id)
      second = User.find(user.id)

      first.update!(email: 'victim@example.com')
      # This instance was loaded before the first request saved, so it
      # still sees attacker@example.com as the pending address
      second.update!(email: 'attacker@example.com')

      user.reload
      expect(user.confirmation_token).to eq second.confirmation_token
      expect(user.unconfirmed_email).to eq 'attacker@example.com'
    end
  end
end
