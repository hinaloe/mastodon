# frozen_string_literal: true

require 'rails_helper'

describe Api::V1::Timelines::PublicController do
  render_views

  let(:user) { Fabricate(:user) }

  before do
    allow(controller).to receive(:doorkeeper_token) { token }
  end

  context 'with a user context' do
    let(:token) { Fabricate(:accessible_access_token, resource_owner_id: user.id, scopes: 'read:statuses') }

    describe 'GET #show' do
      before do
        PostStatusService.new.call(user.account, text: 'New status from user for federated public timeline.')
      end

      it 'returns http success' do
        get :show

        expect(response).to have_http_status(200)
        expect(response.headers['Link'].links.size).to eq(2)
      end
    end

    describe 'GET #show with a quote post' do
      let(:quoted_status) { Fabricate(:status, text: 'quoted') }
      let(:status) { Fabricate(:status, text: 'quoting') }
      let!(:quote) { Fabricate(:quote, status: status, quoted_status: quoted_status, state: :accepted) }

      before do
        Fabricate(:favourite, account: user.account, status: quoted_status)
      end

      it 'includes the quoted post with the relationships of the viewer' do
        get :show

        json = body_as_json.find { |item| item[:id] == status.id.to_s }
        expect(json[:quote]).to include(state: 'accepted', quoted_status: include(id: quoted_status.id.to_s, favourited: true))
      end

      it 'does not serve a stale quote state from the cache' do
        get :show
        quote.reject!
        get :show

        json = body_as_json.find { |item| item[:id] == status.id.to_s }
        expect(json[:quote]).to include(state: 'revoked', quoted_status: nil)
      end
    end

    describe 'GET #show with local only' do
      before do
        PostStatusService.new.call(user.account, text: 'New status from user for local public timeline.')
      end

      it 'returns http success' do
        get :show, params: { local: true }

        expect(response).to have_http_status(200)
        expect(response.headers['Link'].links.size).to eq(2)
      end
    end
  end

  context 'without a user context' do
    let(:token) { Fabricate(:accessible_access_token, resource_owner_id: nil, scopes: 'read:statuses') }

    describe 'GET #show' do
      it 'returns http success' do
        get :show

        expect(response).to have_http_status(200)
        expect(response.headers['Link']).to be_nil
      end
    end
  end
end
