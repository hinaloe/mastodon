# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Api::V1::InCollectionsController, type: :controller do
  render_views

  let(:user)  { Fabricate(:user) }
  let(:scopes) { 'read:collections' }
  let(:token) { Fabricate(:accessible_access_token, resource_owner_id: user.id, scopes: scopes) }

  before do
    allow(controller).to receive(:doorkeeper_token) { token }
  end

  describe 'GET #index' do
    let!(:collection_item) { Fabricate(:collection_item, account: user.account) }

    before { Fabricate(:collection_item) }

    it 'returns the collections featuring the user, with the item to revoke' do
      get :index, params: { account_id: user.account.id }

      expect(response).to have_http_status(200)
      expect(body_as_json[:collections].pluck(:id)).to eq [collection_item.collection_id.to_s]
      expect(body_as_json[:collections].first[:items].pluck(:id)).to eq [collection_item.id.to_s]
    end

    context 'when the user revoked or refused inclusions' do
      before do
        Fabricate(:collection_item, account: user.account, state: :revoked)
        Fabricate(:collection_item, account: user.account, state: :rejected)
      end

      it 'does not list these collections' do
        get :index, params: { account_id: user.account.id }

        expect(body_as_json[:collections].pluck(:id)).to eq [collection_item.collection_id.to_s]
      end
    end

    context 'when the author of a collection is suspended' do
      before do
        Fabricate(:collection_item, account: user.account, collection: Fabricate(:remote_collection, account: Fabricate(:account, domain: 'example.com', suspended: true)))
      end

      it 'does not list the collection' do
        get :index, params: { account_id: user.account.id }

        expect(body_as_json[:collections].pluck(:id)).to eq [collection_item.collection_id.to_s]
      end
    end

    it 'does not fail on out-of-range limit and offset params' do
      get :index, params: { account_id: user.account.id, limit: '0', offset: '-1' }

      expect(response).to have_http_status(200)
      expect(body_as_json[:collections].size).to eq 1
    end

    it 'refuses to list the collections of other accounts' do
      get :index, params: { account_id: Fabricate(:account).id }

      expect(response).to have_http_status(403)
    end

    context 'without a token' do
      let(:token) { nil }

      it 'returns http unauthorized' do
        get :index, params: { account_id: user.account.id }

        expect(response).to have_http_status(401)
      end
    end
  end
end
