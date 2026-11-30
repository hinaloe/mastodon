# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Api::V1::Statuses::QuotesController, type: :controller do
  render_views

  let(:user)  { Fabricate(:user) }
  let(:token) { Fabricate(:accessible_access_token, resource_owner_id: user.id, scopes: scopes) }

  before do
    allow(controller).to receive(:doorkeeper_token) { token }
  end

  describe 'GET #index' do
    let(:scopes) { 'read:statuses' }
    let(:status) { Fabricate(:status, account: user.account) }
    let!(:accepted_quote) { Fabricate(:quote, quoted_status: status, state: :accepted) }
    let!(:rejected_quote) { Fabricate(:quote, quoted_status: status, state: :rejected) }
    let!(:pending_quote) { Fabricate(:quote, quoted_status: status, state: :pending) }
    let!(:accepted_private_quote) { Fabricate(:quote, status: Fabricate(:status, visibility: :private), quoted_status: status, state: :accepted) }

    it 'returns the accepted quotes of the post' do
      get :index, params: { status_id: status.id, limit: 2 }

      expect(response).to have_http_status(200)
      expect(body_as_json.pluck(:id)).to contain_exactly(accepted_quote.status.id.to_s, accepted_private_quote.status.id.to_s)
      expect(response.headers['Link'].find_link(%w(rel next)).href).to eq api_v1_status_quotes_url(status, limit: 2, max_id: accepted_quote.id)
      expect(response.headers['Link'].find_link(%w(rel prev)).href).to eq api_v1_status_quotes_url(status, limit: 2, since_id: accepted_private_quote.id)
    end

    context 'with a different user than the post owner' do
      let(:status) { Fabricate(:status) }

      it 'does not return the quotes the user cannot see' do
        get :index, params: { status_id: status.id, limit: 2 }

        expect(response).to have_http_status(200)
        expect(body_as_json.pluck(:id)).to contain_exactly(accepted_quote.status.id.to_s)
      end

      it 'does not reveal the ids of the quotes the user cannot see in the pagination' do
        get :index, params: { status_id: status.id, limit: 1 }

        expect(body_as_json.pluck(:id)).to contain_exactly(accepted_quote.status.id.to_s)
        expect(response.headers['Link'].to_s).to_not include(accepted_private_quote.id.to_s)
        expect(response.headers['Link'].find_link(%w(rel prev)).href).to eq api_v1_status_quotes_url(status, limit: 1, since_id: accepted_quote.id)
      end

      context 'with several visible quotes' do
        let!(:newer_quote) { Fabricate(:quote, status: Fabricate(:status, visibility: :unlisted), quoted_status: status, state: :accepted) }

        it 'paginates them from the newest one' do
          get :index, params: { status_id: status.id, limit: 1 }

          expect(body_as_json.pluck(:id)).to eq [newer_quote.status.id.to_s]
          expect(response.headers['Link'].find_link(%w(rel next)).href).to eq api_v1_status_quotes_url(status, limit: 1, max_id: newer_quote.id)
        end

        it 'gives the older ones on the next page' do
          get :index, params: { status_id: status.id, limit: 1, max_id: newer_quote.id }

          expect(body_as_json.pluck(:id)).to eq [accepted_quote.status.id.to_s]
        end
      end

      context 'when the user follows the author of a followers-only quoting post' do
        before { user.account.follow!(accepted_private_quote.account) }

        it 'only lists the quoting posts which are public or unlisted' do
          get :index, params: { status_id: status.id, limit: 2 }

          expect(body_as_json.pluck(:id)).to contain_exactly(accepted_quote.status.id.to_s)
        end
      end

      context 'when the user blocks the author of a quoting post' do
        before { user.account.block!(accepted_quote.account) }

        it 'does not list it' do
          get :index, params: { status_id: status.id, limit: 2 }

          expect(response).to have_http_status(200)
          expect(body_as_json).to eq []
        end
      end

      context 'when the author of a quoting post blocks the user' do
        before { accepted_quote.account.block!(user.account) }

        it 'does not list it' do
          get :index, params: { status_id: status.id, limit: 2 }

          expect(response).to have_http_status(200)
          expect(body_as_json).to eq []
        end
      end
    end

    context 'with a token without a user' do
      let(:status) { Fabricate(:status) }
      let(:token) { Fabricate(:accessible_access_token, resource_owner_id: nil, scopes: scopes) }

      it 'does not return the quotes that are not public' do
        get :index, params: { status_id: status.id, limit: 2 }

        expect(response).to have_http_status(200)
        expect(body_as_json.pluck(:id)).to contain_exactly(accepted_quote.status.id.to_s)
      end
    end

    context 'with a direct quoting post' do
      let!(:accepted_direct_quote) { Fabricate(:quote, status: Fabricate(:status, visibility: :direct), quoted_status: status, state: :accepted) }

      it 'lists it to the author of the quoted post' do
        get :index, params: { status_id: status.id }

        expect(body_as_json.pluck(:id)).to include(accepted_direct_quote.status.id.to_s, accepted_private_quote.status.id.to_s)
      end

      context 'with a different user than the post owner' do
        let(:status) { Fabricate(:status) }

        it 'does not list it' do
          get :index, params: { status_id: status.id }

          expect(body_as_json.pluck(:id)).to contain_exactly(accepted_quote.status.id.to_s)
        end
      end
    end

    context 'with a wrong scope' do
      let(:scopes) { 'write:statuses' }

      it 'returns http forbidden' do
        get :index, params: { status_id: status.id }

        expect(response).to have_http_status(403)
      end
    end

    context 'without a token' do
      let(:token) { nil }

      it 'returns http unauthorized' do
        get :index, params: { status_id: status.id }

        expect(response).to have_http_status(401)
      end
    end
  end

  describe 'POST #revoke' do
    let(:scopes) { 'write:statuses' }
    let(:status) { Fabricate(:status, account: user.account) }
    let!(:quote) { Fabricate(:quote, quoted_status: status, state: :accepted) }

    it 'revokes the quote' do
      expect { post :revoke, params: { status_id: status.id, id: quote.status.id } }
        .to change { quote.reload.state }.from('accepted').to('revoked')

      expect(response).to have_http_status(200)
      expect(body_as_json).to include(id: quote.status.id.to_s, quote: a_hash_including(state: 'revoked'))
    end

    context 'with a different user than the post owner' do
      let(:status) { Fabricate(:status) }

      it 'returns http forbidden' do
        post :revoke, params: { status_id: status.id, id: quote.status.id }

        expect(response).to have_http_status(403)
        expect(quote.reload).to be_accepted
      end
    end

    context 'with a pending quote' do
      let!(:quote) { Fabricate(:quote, quoted_status: status, state: :pending) }

      it 'returns http not found' do
        post :revoke, params: { status_id: status.id, id: quote.status.id }

        expect(response).to have_http_status(404)
        expect(quote.reload).to be_pending
      end
    end

    context 'with a quoting post the author cannot see' do
      let!(:quote) { Fabricate(:quote, status: Fabricate(:status, visibility: :private), quoted_status: status, state: :accepted) }

      it 'revokes the quote without exposing the quoting post' do
        post :revoke, params: { status_id: status.id, id: quote.status.id }

        expect(response).to have_http_status(200)
        expect(quote.reload).to be_revoked
        expect(body_as_json).to eq({})
      end
    end

    context 'with a quoting post which has been soft-deleted' do
      before { quote.status.discard }

      it 'revokes the quote without exposing the quoting post' do
        post :revoke, params: { status_id: status.id, id: quote.status_id }

        expect(response).to have_http_status(200)
        expect(quote.reload).to be_revoked
        expect(body_as_json).to eq({})
      end
    end

    context 'with a post quoting another post' do
      it 'returns http not found' do
        post :revoke, params: { status_id: status.id, id: Fabricate(:quote, quoted_status: Fabricate(:status, account: user.account), state: :accepted).status.id }

        expect(response).to have_http_status(404)
      end
    end

    context 'with a wrong scope' do
      let(:scopes) { 'read:statuses' }

      it 'returns http forbidden' do
        post :revoke, params: { status_id: status.id, id: quote.status.id }

        expect(response).to have_http_status(403)
      end
    end
  end
end
