# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Api::V1::CollectionsController, type: :controller do
  render_views

  let(:user)  { Fabricate(:user) }
  let(:scopes) { 'read:collections' }
  let(:token) { Fabricate(:accessible_access_token, resource_owner_id: user.id, scopes: scopes) }

  before do
    allow(controller).to receive(:doorkeeper_token) { token }
  end

  describe 'GET #index' do
    let(:account) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/actor/1') }
    let(:params) { { account_id: account.id } }

    before { Fabricate.times(3, :remote_collection, account:) }

    it 'returns all collections for the given account' do
      get :index, params: params

      expect(response).to have_http_status(200)
      expect(body_as_json[:collections].size).to eq 3
      expect(body_as_json[:collections].first).to include(account_id: account.id.to_s, local: false)
    end

    context 'with limit param' do
      let(:params) { { account_id: account.id, limit: '1' } }

      it 'returns only a single result, with pagination headers' do
        get :index, params: params

        expect(response).to have_http_status(200)
        expect(body_as_json[:collections].size).to eq 1
        expect(response.headers['Link'].find_link(%w(rel next)).href).to eq api_v1_account_collections_url(account, limit: 1, offset: 1)
      end
    end

    context 'with limit and offset params' do
      let(:params) { { account_id: account.id, limit: '1', offset: '1' } }

      it 'returns the correct result and headers' do
        get :index, params: params

        expect(body_as_json[:collections].size).to eq 1
        expect(response.headers['Link'].find_link(%w(rel prev)).href).to eq api_v1_account_collections_url(account, limit: 1, offset: 0)
        expect(response.headers['Link'].find_link(%w(rel next)).href).to eq api_v1_account_collections_url(account, limit: 1, offset: 2)
      end
    end

    context 'with out-of-range limit and offset params' do
      let(:params) { { account_id: account.id, limit: '0', offset: '-5' } }

      it 'returns one result from the start' do
        get :index, params: params

        expect(response).to have_http_status(200)
        expect(body_as_json[:collections].size).to eq 1
        expect(response.headers['Link'].find_link(%w(rel prev))).to be_nil
        expect(response.headers['Link'].find_link(%w(rel next)).href).to eq api_v1_account_collections_url(account, limit: 0, offset: 1)
      end
    end

    context 'with items' do
      let(:blocked) { Fabricate(:account) }

      before do
        collections = account.collections.to_a
        Fabricate(:collection_item, collection: collections.first, state: :accepted)
        Fabricate(:collection_item, collection: collections.first, state: :pending)
        Fabricate(:collection_item, collection: collections.second, account: blocked, state: :accepted)
        user.account.block!(blocked)
      end

      it 'returns the items shown to the user, counted from them' do
        get :index, params: params

        counts = body_as_json[:collections].to_h { |collection| [collection[:id], [collection[:item_count], collection[:items].size]] }
        collections = account.collections.to_a
        expect(counts).to include(collections.first.id.to_s => [1, 1], collections.second.id.to_s => [0, 0])
      end
    end

    context 'when some collections are not discoverable' do
      before { Fabricate(:remote_collection, account:, discoverable: false) }

      it 'hides them' do
        get :index, params: params

        expect(body_as_json[:collections].size).to eq 3
      end
    end

    context 'when the requesting user is blocked by the given account' do
      before { account.block!(user.account) }

      it 'returns an empty array' do
        get :index, params: params

        expect(response).to have_http_status(200)
        expect(body_as_json[:collections]).to eq []
      end
    end

    context 'when the account is suspended' do
      before { account.suspend! }

      it 'returns an empty array' do
        get :index, params: params

        expect(body_as_json[:collections]).to eq []
      end
    end

    context 'without a token' do
      let(:token) { nil }

      it 'returns the collections' do
        get :index, params: params

        expect(response).to have_http_status(200)
        expect(body_as_json[:collections].size).to eq 3
      end
    end

    context 'with a token lacking the scope' do
      let(:scopes) { 'write' }

      it 'returns http forbidden' do
        get :index, params: params

        expect(response).to have_http_status(403)
      end
    end
  end

  describe 'GET #show' do
    let(:collection) { Fabricate(:remote_collection, description_html: '<p>People to <script>alert(1)</script>follow</p>') }
    let!(:items) { Fabricate.times(2, :collection_item, collection:) }

    before do
      Fabricate(:collection_item, collection:, state: :revoked)
      Fabricate(:unverified_remote_collection_item, collection:)
    end

    it 'returns the collection with its accepted items and their accounts' do
      get :show, params: { id: collection.id }

      expect(response).to have_http_status(200)
      expect(body_as_json[:collection]).to include(
        id: collection.id.to_s,
        uri: collection.uri,
        name: collection.name,
        description: '<p>People to follow</p>',
        item_count: 2
      )
      expect(body_as_json[:collection][:items].pluck(:id)).to eq(items.map { |item| item.id.to_s })
      expect(body_as_json[:accounts].pluck(:id)).to eq([collection.account_id.to_s] + items.map { |item| item.account_id.to_s })
    end

    context 'when the user has blocked an account' do
      before { user.account.block!(items.first.account) }

      it 'only includes the non-blocked account in the response' do
        get :show, params: { id: collection.id }

        expect(body_as_json[:collection][:items].pluck(:id)).to eq [items.last.id.to_s]
      end
    end

    context 'when the author of the collection blocks the user' do
      before { collection.account.block!(user.account) }

      it 'returns http forbidden' do
        get :show, params: { id: collection.id }

        expect(response).to have_http_status(403)
      end
    end

    context 'when the author of the collection is suspended' do
      before { collection.account.suspend! }

      it 'returns http forbidden' do
        get :show, params: { id: collection.id }

        expect(response).to have_http_status(403)
      end
    end

    context 'when the collection does not exist' do
      it 'returns http not found' do
        get :show, params: { id: -1 }

        expect(response).to have_http_status(404)
      end
    end
  end
end
