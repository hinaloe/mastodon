# frozen_string_literal: true

require 'rails_helper'

# See GHSA-32f6-v6fv-7vfh. The LDAP and PAM strategies sign users in from the
# `user[email]` and `user[password]` parameters. They must not sign in users
# who have a second factor, nor work outside of the sign-in form.
describe 'LDAP and PAM authentication strategies' do
  let(:password) { 'external password' }
  let(:user) { Fabricate(:user, email: 'alice@example.com', password: 'local password') }

  shared_examples 'an external authentication strategy' do |strategy, setting, method|
    around do |example|
      strategies = Devise.warden_config.default_strategies(scope: :user)
      original   = strategies.dup
      strategies.unshift(strategy)
      Devise.public_send("#{setting}=", true)
      example.run
    ensure
      Devise.public_send("#{setting}=", false)
      strategies.replace(original)
    end

    before do
      allow(User).to receive(method) do |params|
        user if params[:email] == user.email && params[:password] == password
      end
    end

    def sign_in_with_external_password
      post '/auth/sign_in', params: { user: { email: user.email, password: password } }
    end

    context 'when the user has no second factor' do
      it 'signs the user in from the sign-in form' do
        sign_in_with_external_password

        expect(controller.current_user).to eq user
      end
    end

    context 'when the user has only a security key as second factor' do
      before do
        user.update!(webauthn_id: WebAuthn.generate_user_id)
        Fabricate(:webauthn_credential, user_id: user.id)
      end

      it 'asks for the second factor instead of signing in' do
        sign_in_with_external_password

        expect(controller.current_user).to be_nil
      end
    end

    context 'when the user has TOTP as second factor' do
      before do
        user.update!(otp_required_for_login: true, otp_secret: User.generate_otp_secret(32))
      end

      it 'asks for the second factor instead of signing in' do
        sign_in_with_external_password

        expect(controller.current_user).to be_nil
      end
    end

    context 'when the credentials are sent to another page' do
      it 'does not sign the user in' do
        get '/settings/profile', params: { user: { email: user.email, password: password } }

        expect(response).to redirect_to('/auth/sign_in')
      end

      it 'does not sign the user in through a POST either' do
        put '/settings/profile', params: { user: { email: user.email, password: password }, account: { display_name: 'Mallory' } }

        expect(response).to redirect_to('/auth/sign_in')
        expect(user.account.reload.display_name).to_not eq 'Mallory'
      end
    end

    context 'when the user parameter is not a hash' do
      it 'does not raise' do
        get '/settings/profile', params: { user: 'alice' }

        expect(response).to redirect_to('/auth/sign_in')
      end
    end
  end

  describe 'LDAP' do
    it_behaves_like 'an external authentication strategy', :two_factor_ldap_authenticatable, :ldap_authentication, :authenticate_with_ldap
  end

  describe 'PAM' do
    it_behaves_like 'an external authentication strategy', :two_factor_pam_authenticatable, :pam_authentication, :authenticate_with_pam
  end
end
