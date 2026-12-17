# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'POST /oauth/token' do
  let(:application) { Fabricate(:application, scopes: 'read write', redirect_uri: 'urn:ietf:wg:oauth:2.0:oob') }
  let(:body) { JSON.parse(response.body) }

  context "with grant_type 'password'" do
    let(:password) { 'correct horse battery staple' }
    let!(:user) { Fabricate(:user, password: password) }

    before do
      post '/oauth/token', params: {
        grant_type: 'password',
        client_id: application.uid,
        client_secret: application.secret,
        username: user.email,
        password: password,
        scope: 'read',
      }
    end

    it 'rejects the grant type even with valid credentials' do
      expect(response).to have_http_status(400)
      expect(body['error']).to eq 'unsupported_grant_type'
    end

    it 'does not issue an access token' do
      expect(Doorkeeper::AccessToken.where(resource_owner_id: user.id)).to_not exist
    end
  end

  context "with grant_type 'client_credentials'" do
    before do
      post '/oauth/token', params: {
        grant_type: 'client_credentials',
        client_id: application.uid,
        client_secret: application.secret,
        scope: 'read',
      }
    end

    it 'issues an application token' do
      expect(response).to have_http_status(200)
      expect(body['access_token']).to be_present
    end
  end

  context "with grant_type 'authorization_code'" do
    let(:user) { Fabricate(:user) }
    let(:grant) { Doorkeeper::AccessGrant.create!(application: application, resource_owner_id: user.id, redirect_uri: 'urn:ietf:wg:oauth:2.0:oob', scopes: 'read', expires_in: 10.minutes) }

    before do
      post '/oauth/token', params: {
        grant_type: 'authorization_code',
        client_id: application.uid,
        client_secret: application.secret,
        redirect_uri: 'urn:ietf:wg:oauth:2.0:oob',
        code: grant.token,
      }
    end

    it 'issues a user token' do
      expect(response).to have_http_status(200)
      expect(Doorkeeper::AccessToken.find_by(token: body['access_token']).resource_owner_id).to eq user.id
    end
  end
end
