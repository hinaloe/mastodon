# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Api::V1::CollectionItemsController, type: :controller do
  render_views

  let(:user)  { Fabricate(:user) }
  let(:scopes) { 'write:collections' }
  let(:token) { Fabricate(:accessible_access_token, resource_owner_id: user.id, scopes: scopes) }
  let(:collection) { Fabricate(:remote_collection) }
  let(:collection_item) { Fabricate(:collection_item, collection:, account: user.account) }
  let(:service) { instance_double(RevokeCollectionItemService, call: true) }

  before do
    allow(controller).to receive(:doorkeeper_token) { token }
    allow(RevokeCollectionItemService).to receive(:new).and_return(service)
  end

  describe 'POST #revoke' do
    it 'revokes the inclusion of the user' do
      post :revoke, params: { collection_id: collection.id, id: collection_item.id }

      expect(response).to have_http_status(200)
      expect(service).to have_received(:call).with(collection_item)
    end

    context 'when the item features someone else' do
      let(:collection_item) { Fabricate(:collection_item, collection:) }

      it 'returns http forbidden' do
        post :revoke, params: { collection_id: collection.id, id: collection_item.id }

        expect(response).to have_http_status(403)
        expect(service).to_not have_received(:call)
      end
    end

    context 'when the item was already revoked' do
      let(:collection_item) { Fabricate(:collection_item, collection:, account: user.account, state: :revoked) }

      it 'does nothing' do
        post :revoke, params: { collection_id: collection.id, id: collection_item.id }

        expect(response).to have_http_status(200)
        expect(service).to_not have_received(:call)
      end
    end

    context 'when the item belongs to another collection' do
      it 'returns http not found' do
        post :revoke, params: { collection_id: Fabricate(:remote_collection).id, id: collection_item.id }

        expect(response).to have_http_status(404)
      end
    end

    context 'with a token lacking the scope' do
      let(:scopes) { 'read' }

      it 'returns http forbidden' do
        post :revoke, params: { collection_id: collection.id, id: collection_item.id }

        expect(response).to have_http_status(403)
      end
    end
  end
end
