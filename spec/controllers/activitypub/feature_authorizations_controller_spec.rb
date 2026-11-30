# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActivityPub::FeatureAuthorizationsController, type: :controller do
  let(:account) { Fabricate(:account) }
  let(:collection) { Fabricate(:remote_collection) }
  let(:state) { :accepted }
  let(:collection_item) { Fabricate(:collection_item, collection:, account:, state:) }
  let(:remote_querier) { nil }
  let(:authorized_fetch_mode) { false }

  before do
    allow(controller).to receive_messages(signed_request_account: remote_querier, authorized_fetch_mode?: authorized_fetch_mode)
  end

  describe 'GET #show' do
    subject(:response) { get :show, params: { account_username: username, id: collection_item.id } }

    let(:username) { account.username }
    let(:body) { body_as_json }

    context 'with an accepted collection item' do
      it 'returns the authorization' do
        expect(response).to have_http_status(200)
        expect(response.media_type).to eq 'application/activity+json'
        expect(response.headers['Cache-Control']).to include 'public'
        expect(body).to include(
          id: ActivityPub::TagManager.instance.feature_authorization_uri_for(collection_item),
          type: 'FeatureAuthorization',
          interactingObject: collection.uri,
          interactionTarget: ActivityPub::TagManager.instance.uri_for(account)
        )
      end
    end

    context 'with a revoked collection item' do
      let(:state) { :revoked }

      it 'returns http not found' do
        expect(response).to have_http_status(404)
      end
    end

    context 'when asking for the authorization of another account' do
      let(:username) { Fabricate(:account).username }

      it 'returns http not found' do
        expect(response).to have_http_status(404)
      end
    end

    context 'when the author of the collection is suspended' do
      before { collection.account.suspend! }

      it 'returns http not found' do
        expect(response).to have_http_status(404)
      end
    end

    context 'when the author of the collection blocks the requester' do
      let(:remote_querier) { Fabricate(:account, domain: 'other.example') }

      before { collection.account.block!(remote_querier) }

      it 'returns http not found' do
        expect(response).to have_http_status(404)
      end
    end

    context 'when the featured account is suspended' do
      before { account.suspend! }

      it 'does not return the authorization' do
        expect(response).to_not have_http_status(200)
      end
    end

    context 'in authorized fetch mode' do
      let(:authorized_fetch_mode) { true }

      context 'without a signature' do
        it 'returns http unauthorized' do
          expect(response).to have_http_status(401)
        end
      end

      context 'with a signature' do
        let(:remote_querier) { Fabricate(:account, domain: 'other.example') }

        it 'returns the authorization, varying on the signature' do
          expect(response).to have_http_status(200)
          expect(response.headers['Vary']).to include 'Signature'
          expect(response.headers['Cache-Control'].to_s).to_not include 'public'
        end
      end
    end
  end
end
