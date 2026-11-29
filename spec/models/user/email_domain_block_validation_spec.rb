# frozen_string_literal: true

require 'rails_helper'

RSpec.describe User, type: :model do
  describe 'email domain blocks' do
    it 'rejects a new account on a subdomain of a blocked domain' do
      Fabricate(:email_domain_block, domain: 'blocked.example')
      user = Fabricate.build(:user, email: 'nyarn@mail.blocked.example', confirmed_at: nil)

      expect(user).to_not be_valid
      expect(user.errors.details[:email]).to include(error: :blocked)
    end

    it 'rejects changing the address of a pending account to a blocked domain' do
      user = Fabricate(:user, email: 'nyarn@example.com', confirmed_at: nil)
      Fabricate(:email_domain_block, domain: 'blocked.example')
      user.email = 'nyarn@mail.blocked.example'

      expect(user).to_not be_valid
      expect(user.errors.details[:email]).to include(error: :blocked)
    end

    context 'with a pending account whose domain was blocked after it signed up' do
      let(:user) { Fabricate(:user, email: 'nyarn@mail.blocked.example', confirmed_at: nil) }

      before do
        # set_approved approves new users when registrations are open
        user.update_column(:approved, false)
        Fabricate(:email_domain_block, domain: 'blocked.example')
      end

      it 'can still be approved' do
        expect { user.approve! }.to_not raise_error
        expect(user.reload.approved?).to be true
      end

      it 'can still be disabled' do
        expect { user.disable! }.to_not raise_error
        expect(user.reload.disabled?).to be true
      end
    end
  end
end
