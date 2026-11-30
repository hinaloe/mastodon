# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActivityPub::QuoteAuthorizationsController, type: :controller do
  let(:account) { Fabricate(:account) }
  let(:quoted_status) { Fabricate(:status, account: account) }
  let(:quoting_account) { Fabricate(:account, domain: 'example.com') }
  let(:quoting_status) { Fabricate(:status, account: quoting_account, uri: 'https://example.com/statuses/1', url: 'https://example.com/@quoter/1') }
  let(:quote) { Fabricate(:quote, status: quoting_status, quoted_status: quoted_status, state: :accepted) }
  let(:remote_querier) { nil }
  let(:authorized_fetch_mode) { false }

  before do
    allow(controller).to receive_messages(signed_request_account: remote_querier, authorized_fetch_mode?: authorized_fetch_mode)
  end

  describe 'GET #show' do
    subject(:response) { get :show, params: { account_username: username, id: quote.id } }

    let(:username) { account.username }
    let(:body) { body_as_json }

    context 'with an accepted quote' do
      it 'returns the authorization' do
        expect(response).to have_http_status(200)
        expect(response.media_type).to eq 'application/activity+json'
        expect(response.headers['Cache-Control']).to include 'public'
        expect(body).to include(
          id: ActivityPub::TagManager.instance.approval_uri_for(quote),
          type: 'QuoteAuthorization',
          attributedTo: ActivityPub::TagManager.instance.uri_for(account),
          interactingObject: quoting_status.uri,
          interactionTarget: ActivityPub::TagManager.instance.uri_for(quoted_status)
        )
      end
    end

    context 'when the quoting post is followers-only' do
      let(:quoting_status) { Fabricate(:status, account: quoting_account, visibility: :private, uri: 'https://example.com/statuses/1', url: 'https://example.com/@quoter/1') }

      context 'without a signature, or with one which could not be verified' do
        it 'returns http unauthorized, which verifiers retry' do
          expect(response).to have_http_status(401)
        end
      end

      context 'with a signature from another server not known to host followers of the quoting author' do
        let(:remote_querier) { Fabricate(:account, domain: 'other.example') }

        # We cannot know who follows a remote account on third-party servers,
        # which verify the quote too
        it 'returns the authorization' do
          expect(response).to have_http_status(200)
        end
      end

      context 'with a signature from another server with followers of the quoting author' do
        let(:remote_querier) { Fabricate(:account, domain: 'other.example') }

        before { Fabricate(:account, domain: 'other.example').follow!(quoting_account) }

        it 'returns the authorization without public caching' do
          expect(response).to have_http_status(200)
          expect(response.headers['Cache-Control'].to_s).to_not include 'public'
          expect(response.headers['Vary']).to include 'Signature'
          expect(body).to include(type: 'QuoteAuthorization', interactingObject: quoting_status.uri)
        end
      end

      context 'with a signature from the server of the quoting post' do
        let(:remote_querier) { Fabricate(:account, domain: 'example.com') }

        it 'returns the authorization without public caching' do
          expect(response).to have_http_status(200)
          expect(response.headers['Cache-Control'].to_s).to_not include 'public'
          expect(response.headers['Vary']).to include 'Signature'
          expect(body).to include(type: 'QuoteAuthorization', interactingObject: quoting_status.uri)
        end
      end

      context 'when the quoting post is local' do
        let(:quoting_account) { Fabricate(:account) }
        let(:quoting_status) { Fabricate(:status, account: quoting_account, visibility: :private) }

        context 'with a signature from a server with followers of the quoting author' do
          let(:remote_querier) { Fabricate(:account, domain: 'other.example') }

          before { Fabricate(:account, domain: 'other.example').follow!(quoting_account) }

          it 'returns the authorization' do
            expect(response).to have_http_status(200)
          end
        end

        context 'with a signature from a server without followers of the quoting author' do
          let(:remote_querier) { Fabricate(:account, domain: 'other.example') }

          it 'returns the authorization' do
            expect(response).to have_http_status(200)
          end
        end
      end
    end

    context 'with the URL of another account' do
      let(:username) { Fabricate(:account).username }

      it 'returns http not found' do
        expect(response).to have_http_status(404)
      end
    end

    context 'with the URL of the quoting account' do
      let(:quoting_account) { Fabricate(:account) }
      let(:quoting_status) { Fabricate(:status, account: quoting_account) }
      let(:username) { quoting_account.username }

      it 'returns http not found' do
        expect(response).to have_http_status(404)
      end
    end

    %i(pending rejected revoked deleted).each do |state|
      context "with a #{state} quote" do
        before { quote.update!(state: state) }

        it 'returns http not found' do
          expect(response).to have_http_status(404)
        end
      end
    end

    context 'when the quoted post has been deleted' do
      before { quoted_status.discard }

      it 'returns http not found' do
        expect(response).to have_http_status(404)
      end
    end

    context 'when the quoting post has been deleted' do
      before { quoting_status.discard }

      it 'returns http not found' do
        expect(response).to have_http_status(404)
      end
    end

    context 'with authorized fetch mode' do
      let(:authorized_fetch_mode) { true }

      context 'without a signature' do
        it 'returns http unauthorized' do
          expect(response).to have_http_status(401)
        end
      end

      context 'with a signature' do
        let(:remote_querier) { Fabricate(:account, domain: 'other.example') }

        it 'returns the authorization without public caching' do
          expect(response).to have_http_status(200)
          expect(response.headers['Cache-Control'].to_s).to_not include 'public'
          expect(response.headers['Vary']).to include 'Signature'
          expect(body).to include(type: 'QuoteAuthorization')
        end

        context 'when the author blocks the requester' do
          before { account.block!(remote_querier) }

          it 'returns http not found' do
            expect(response).to have_http_status(404)
          end
        end

        context 'when the author blocks the domain of the requester' do
          before { account.block_domain!(remote_querier.domain) }

          it 'returns http not found' do
            expect(response).to have_http_status(404)
          end
        end
      end
    end
  end
end
