# frozen_string_literal: true

require 'rails_helper'

describe Auth::PasswordsController, type: :controller do
  include Devise::Test::ControllerHelpers

  describe 'GET #new' do
    it 'returns http success' do
      @request.env['devise.mapping'] = Devise.mappings[:user]
      get :new
      expect(response).to have_http_status(200)
    end
  end

  describe 'GET #edit' do
    let(:user) { Fabricate(:user) }

    before do
      request.env['devise.mapping'] = Devise.mappings[:user]
      @token = user.send_reset_password_instructions
    end

    context 'with valid reset_password_token' do
      it 'returns http success' do
        get :edit, params: { reset_password_token: @token }
        expect(response).to have_http_status(200)
      end
    end

    context 'with invalid reset_password_token' do
      it 'redirects to #new' do
        get :edit, params: { reset_password_token: 'some_invalid_value' }
        expect(response).to redirect_to subject.new_password_path(subject.send(:resource_name))
      end
    end
  end

  describe 'PUT #update' do
    let(:user) { Fabricate(:user) }
    let(:password) { 'reset0password' }
    let!(:session_activation) { Fabricate(:session_activation, user: user) }
    let!(:access_token) { Fabricate(:accessible_access_token, resource_owner_id: user.id) }
    let!(:access_grant) { Doorkeeper::AccessGrant.create!(application: Fabricate(:application), resource_owner_id: user.id, redirect_uri: 'http://example.com/callback', expires_in: 10.minutes) }
    let!(:web_push_subscription) { Fabricate(:web_push_subscription, access_token: access_token) }
    let!(:other_access_token) { Fabricate(:accessible_access_token, resource_owner_id: Fabricate(:user).id) }

    before do
      request.env['devise.mapping'] = Devise.mappings[:user]
      @token = user.send_reset_password_instructions
    end

    context 'with valid reset_password_token' do
      before do
        put :update, params: { user: { password: password, password_confirmation: password, reset_password_token: @token } }
      end

      it 'redirects to sign in' do
        expect(response).to redirect_to '/auth/sign_in'
      end

      it 'changes password' do
        expect(User.find(user.id).valid_password?(password)).to be true
      end

      it 'deactivates all sessions' do
        expect(user.session_activations.count).to eq 0
      end

      it 'revokes all access tokens and grants of the user' do
        expect(access_token.reload.revoked_at).to be_present
        expect(access_grant.reload.revoked_at).to be_present
        expect(Doorkeeper::AccessToken.active_for(user).count).to eq 0
      end

      it 'leaves access tokens of other users alone' do
        expect(other_access_token.reload.revoked_at).to be_nil
      end

      it 'removes push subscriptions' do
        expect(Web::PushSubscription.where(id: web_push_subscription.id)).to_not exist
      end
    end

    shared_examples 'a failed reset' do
      it 'retains password' do
        expect(User.find(user.id).valid_password?(user.password)).to be true
      end

      it 'keeps sessions' do
        expect(user.session_activations.count).to eq 1
      end

      it 'does not revoke access tokens or grants' do
        expect(access_token.reload.revoked_at).to be_nil
        expect(access_grant.reload.revoked_at).to be_nil
      end

      it 'keeps push subscriptions' do
        expect(Web::PushSubscription.where(id: web_push_subscription.id)).to exist
      end
    end

    context 'with invalid reset_password_token' do
      before do
        put :update, params: { user: { password: password, password_confirmation: password, reset_password_token: 'some_invalid_value' } }
      end

      it 'renders the form again' do
        expect(response).to render_template(:edit)
      end

      it_behaves_like 'a failed reset'
    end

    context 'with mismatched password confirmation' do
      before do
        put :update, params: { user: { password: password, password_confirmation: 'something else', reset_password_token: @token } }
      end

      it 'renders the form again' do
        expect(response).to render_template(:edit)
      end

      it_behaves_like 'a failed reset'
    end
  end
end
