require 'rails_helper'

RSpec.describe Api::V1::StatusesController, type: :controller do
  render_views

  let(:user)  { Fabricate(:user) }
  let(:app)   { Fabricate(:application, name: 'Test app', website: 'http://testapp.com') }
  let(:token) { Fabricate(:accessible_access_token, resource_owner_id: user.id, application: app, scopes: scopes) }

  context 'with an oauth token' do
    before do
      allow(controller).to receive(:doorkeeper_token) { token }
    end

    describe 'GET #show' do
      let(:scopes) { 'read:statuses' }
      let(:status) { Fabricate(:status, account: user.account) }

      it 'returns http success' do
        get :show, params: { id: status.id }
        expect(response).to have_http_status(200)
      end
    end

    describe 'GET #context' do
      let(:scopes) { 'read:statuses' }
      let(:status) { Fabricate(:status, account: user.account) }

      before do
        Fabricate(:status, account: user.account, thread: status)
      end

      it 'returns http success' do
        get :context, params: { id: status.id }
        expect(response).to have_http_status(200)
      end

      context 'with a remote post whose replies were not fetched recently' do
        let(:status) { Fabricate(:status, account: Fabricate(:account, domain: 'example.com'), uri: 'https://example.com/statuses/1', created_at: 1.hour.ago) }

        it 'queues fetching its replies' do
          allow(ActivityPub::FetchAllRepliesWorker).to receive(:perform_async)
          get :context, params: { id: status.id }
          expect(ActivityPub::FetchAllRepliesWorker).to have_received(:perform_async).with(status.id)
        end
      end
    end

    describe 'POST #create' do
      let(:scopes) { 'write:statuses' }

      context do
        before do
          post :create, params: { status: 'Hello world' }
        end

        it 'returns http success' do
          expect(response).to have_http_status(200)
        end

        it 'returns rate limit headers' do
          expect(response.headers['X-RateLimit-Limit']).to eq RateLimiter::FAMILIES[:statuses][:limit].to_s
          expect(response.headers['X-RateLimit-Remaining']).to eq (RateLimiter::FAMILIES[:statuses][:limit] - 1).to_s
        end
      end

      context 'with missing parameters' do
        before do
          post :create, params: {}
        end

        it 'returns http unprocessable entity' do
          expect(response).to have_http_status(422)
        end

        it 'returns rate limit headers' do
          expect(response.headers['X-RateLimit-Limit']).to eq RateLimiter::FAMILIES[:statuses][:limit].to_s
        end
      end

      context 'with a quote policy' do
        it 'returns the post with that quote policy' do
          post :create, params: { status: 'Hello world', quote_approval_policy: 'followers' }

          expect(response).to have_http_status(200)
          expect(body_as_json[:quote_approval]).to eq(automatic: ['followers'], manual: [], current_user: 'automatic')
        end
      end

      context 'without a quote policy, when the user defaults to nobody' do
        before { user.settings['default_quote_policy'] = 'nobody' }

        it 'returns the post with the default quote policy of the user' do
          post :create, params: { status: 'Hello world' }

          expect(response).to have_http_status(200)
          expect(body_as_json[:quote_approval]).to eq(automatic: [], manual: [], current_user: 'automatic')
        end
      end

      context 'with a self-quote post' do
        let!(:quoted_status) { Fabricate(:status, account: user.account) }

        it 'returns a quote post' do
          expect { post :create, params: { status: 'Hello world, this is a self-quote', quoted_status_id: quoted_status.id } }.to change(user.account.statuses, :count).by(1)

          expect(response).to have_http_status(200)
          expect(body_as_json[:quote]).to include(state: 'accepted', quoted_status: a_hash_including(id: quoted_status.id.to_s))
        end
      end

      context 'with a self-quote post and a CW but no text' do
        let(:quoted_status) { Fabricate(:status, account: user.account) }

        it 'returns a quote post linking to the quoted post' do
          post :create, params: { spoiler_text: 'this is a CW', quoted_status_id: quoted_status.id }

          expect(response).to have_http_status(200)
          expect(body_as_json[:quote]).to be_present
          expect(body_as_json[:spoiler_text]).to eq 'this is a CW'
          expect(body_as_json[:content]).to include('RE: ')
        end
      end

      context 'with a quote of a post which can be quoted' do
        let(:quoted_status) { Fabricate(:status, quote_approval_policy: InteractionPolicy::POLICY_FLAGS[:public] << 16) }
        let(:params) { { status: 'Hello, this is a quote', quoted_status_id: quoted_status.id, visibility: 'unlisted' } }

        it 'returns a quote post' do
          expect { post :create, params: params }.to change(user.account.statuses, :count).by(1)

          expect(response).to have_http_status(200)
          expect(body_as_json[:quote]).to include(state: 'accepted')
        end

        context 'when the quoter is blocked by the quotee' do
          before { quoted_status.account.block!(user.account) }

          it 'returns an error and does not create a post' do
            expect { post :create, params: params }.to_not change(user.account.statuses, :count)

            expect(response).to have_http_status(404)
          end
        end

        context 'when the quotee is blocked by the quoter' do
          before { user.account.block!(quoted_status.account) }

          it 'returns an error and does not create a post' do
            expect { post :create, params: params }.to_not change(user.account.statuses, :count)

            expect(response).to have_http_status(404)
          end
        end

        context 'when quoting a boost of the post' do
          let(:reblog) { Fabricate(:status, reblog: quoted_status) }

          it 'quotes the boosted post' do
            post :create, params: { status: 'Hello, this is a quote', quoted_status_id: reblog.id }

            expect(response).to have_http_status(200)
            expect(body_as_json[:quote][:quoted_status][:id]).to eq quoted_status.id.to_s
          end
        end

        context 'with a private mention not mentioning the quoted account' do
          it 'returns an error and does not create a post' do
            expect { post :create, params: params.merge(visibility: 'direct') }.to_not change(user.account.statuses, :count)

            expect(response).to have_http_status(422)
          end
        end

        context 'with a private mention mentioning the quoted account' do
          it 'returns a quote post' do
            expect { post :create, params: params.merge(status: "Hello @#{quoted_status.account.acct}, this is a quote", visibility: 'direct') }.to change(user.account.statuses, :count).by(1)

            expect(response).to have_http_status(200)
            expect(body_as_json[:quote]).to be_present
          end
        end
      end

      context 'with a quote of a post which cannot be quoted' do
        let(:quoted_status) { Fabricate(:status, quote_approval_policy: 0) }

        it 'returns an error and does not create a post' do
          expect { post :create, params: { status: 'Hello, this is a quote', quoted_status_id: quoted_status.id } }.to_not change(user.account.statuses, :count)

          expect(response).to have_http_status(404)
        end
      end

      context 'with a quote of a private post of someone else' do
        let(:quoted_status) { Fabricate(:status, visibility: :private, quote_approval_policy: InteractionPolicy::POLICY_FLAGS[:public] << 16) }

        before { user.account.follow!(quoted_status.account) }

        it 'returns an error and does not create a post' do
          expect { post :create, params: { status: 'Hello, this is a quote', quoted_status_id: quoted_status.id } }.to_not change(user.account.statuses, :count)

          expect(response).to have_http_status(404)
        end
      end

      context 'when exceeding rate limit' do
        before do
          rate_limiter = RateLimiter.new(user.account, family: :statuses)
          300.times { rate_limiter.record! }
          post :create, params: { status: 'Hello world' }
        end

        it 'returns http too many requests' do
          expect(response).to have_http_status(429)
        end

        it 'returns rate limit headers' do
          expect(response.headers['X-RateLimit-Limit']).to eq RateLimiter::FAMILIES[:statuses][:limit].to_s
          expect(response.headers['X-RateLimit-Remaining']).to eq '0'
        end
      end
    end

    describe 'DELETE #destroy' do
      let(:scopes) { 'write:statuses' }
      let(:status) { Fabricate(:status, account: user.account) }

      before do
        post :destroy, params: { id: status.id }
      end

      it 'returns http success' do
        expect(response).to have_http_status(200)
      end

      it 'removes the status' do
        expect(Status.find_by(id: status.id)).to be nil
      end
    end

    describe 'PUT #update' do
      let(:scopes) { 'write:statuses' }
      let(:status) { Fabricate(:status, account: user.account) }

      before do
        put :update, params: { id: status.id, status: 'I am updated' }
      end

      it 'returns http success' do
        expect(response).to have_http_status(200)
      end

      it 'updates the status' do
        expect(status.reload.text).to eq 'I am updated'
      end
    end

    describe 'PUT #update of the quote policy' do
      let(:scopes) { 'write:statuses' }
      let(:status) { Fabricate(:status, account: user.account, quote_approval_policy: 0) }

      it 'updates only the quote policy when only it changes' do
        expect { put :update, params: { id: status.id, status: status.text, quote_approval_policy: 'public' } }
          .to change { status.reload.quote_approval_policy }.to(InteractionPolicy::POLICY_FLAGS[:public] << 16)

        expect(response).to have_http_status(200)
        expect(body_as_json[:quote_approval]).to include(automatic: ['public'])
      end

      it 'preserves the quote policy when it is omitted' do
        expect { put :update, params: { id: status.id, status: 'I am updated' } }
          .to_not(change { status.reload.quote_approval_policy })

        expect(response).to have_http_status(200)
      end

      it 'refuses an unknown quote policy' do
        put :update, params: { id: status.id, status: 'I am updated', quote_approval_policy: 'everyone' }

        expect(response).to have_http_status(422)
        expect(status.reload.text).to_not eq 'I am updated'
      end
    end
  end

  context 'without an oauth token' do
    before do
      allow(controller).to receive(:doorkeeper_token) { nil }
    end

    context 'with a private status' do
      let(:status) { Fabricate(:status, account: user.account, visibility: :private) }

      describe 'GET #show' do
        it 'returns http unauthorized' do
          get :show, params: { id: status.id }
          expect(response).to have_http_status(404)
        end
      end

      describe 'GET #context' do
        before do
          Fabricate(:status, account: user.account, thread: status)
        end

        it 'returns http unauthorized' do
          get :context, params: { id: status.id }
          expect(response).to have_http_status(404)
        end
      end
    end

    context 'with a public status' do
      let(:status) { Fabricate(:status, account: user.account, visibility: :public) }

      describe 'GET #show' do
        it 'returns http success' do
          get :show, params: { id: status.id }
          expect(response).to have_http_status(200)
        end
      end

      describe 'GET #context' do
        before do
          Fabricate(:status, account: user.account, thread: status)
        end

        it 'returns http success' do
          get :context, params: { id: status.id }
          expect(response).to have_http_status(200)
        end
      end
    end
  end
end
