# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActivityPub::VerifyQuoteService, type: :service do
  subject { described_class.new }

  let(:account) { Fabricate(:account, domain: 'a.example.com', uri: 'https://a.example.com/users/alice') }
  let(:quoted_account) { Fabricate(:account, domain: 'b.example.com', uri: 'https://b.example.com/users/bob') }
  let(:quoted_status) { Fabricate(:status, account: quoted_account, uri: 'https://b.example.com/statuses/1') }
  let(:status) { Fabricate(:status, account: account, uri: 'https://a.example.com/statuses/1') }
  let(:quote) { Fabricate(:quote, status: status, quoted_status: quoted_status, approval_uri: approval_uri_record) }

  shared_examples 'common behavior' do
    context 'with an unfetchable approval URI' do
      let(:approval_uri) { 'https://b.example.com/approvals/1234' }

      before do
        stub_request(:get, approval_uri)
          .to_return(status: 404)
      end

      context 'with an already-fetched post' do
        it 'does not update the status' do
          expect { subject.call(quote, approval_uri_arg) }
            .to change(quote, :state).to('rejected')
        end
      end

      context 'when asked to keep the quote pending' do
        it 'does not reject the quote' do
          expect { subject.call(quote, approval_uri_arg, keep_pending: true) }
            .to_not change(quote, :state)
        end
      end

      context 'with an already-verified quote' do
        let(:quote) { Fabricate(:quote, status: status, quoted_status: quoted_status, approval_uri: approval_uri_record, state: :accepted) }

        it 'rejects the quote' do
          expect { subject.call(quote, approval_uri_arg) }
            .to change(quote, :state).to('revoked')
        end
      end
    end

    context 'with an approval URI' do
      let(:approval_uri) { 'https://b.example.com/approvals/1234' }

      let(:approval_type) { 'QuoteAuthorization' }
      let(:approval_id) { approval_uri }
      let(:approval_attributed_to) { ActivityPub::TagManager.instance.uri_for(quoted_account) }
      let(:approval_interacting_object) { ActivityPub::TagManager.instance.uri_for(status) }
      let(:approval_interaction_target) { ActivityPub::TagManager.instance.uri_for(quoted_status) }

      let(:json) do
        {
          '@context': [
            'https://www.w3.org/ns/activitystreams',
            {
              QuoteAuthorization: 'https://w3id.org/fep/044f#QuoteAuthorization',
              gts: 'https://gotosocial.org/ns#',
              interactionPolicy: {
                '@id': 'gts:interactionPolicy',
                '@type': '@id',
              },
              interactingObject: {
                '@id': 'gts:interactingObject',
                '@type': '@id',
              },
              interactionTarget: {
                '@id': 'gts:interactionTarget',
                '@type': '@id',
              },
            },
          ],
          type: approval_type,
          id: approval_id,
          attributedTo: approval_attributed_to,
          interactingObject: approval_interacting_object,
          interactionTarget: approval_interaction_target,
        }.with_indifferent_access
      end

      before do
        stub_request(:get, approval_uri)
          .to_return(status: 200, body: json.to_json, headers: { 'Content-Type': 'application/activity+json' })
      end

      context 'with a valid activity for already-fetched posts' do
        it 'updates the status' do
          expect { subject.call(quote, approval_uri_arg) }
            .to change(quote, :state).to('accepted')

          expect(a_request(:get, approval_uri))
            .to have_been_made.once
        end
      end

      context 'with a valid activity for a post that is not known yet' do
        let(:quoted_status) { nil }

        let(:approval_interaction_target) { 'https://b.example.com/unknown-quoted' }
        let(:quoted_object) do
          {
            '@context': 'https://www.w3.org/ns/activitystreams',
            type: 'Note',
            id: 'https://b.example.com/unknown-quoted',
            to: 'https://www.w3.org/ns/activitystreams#Public',
            attributedTo: ActivityPub::TagManager.instance.uri_for(quoted_account),
            content: 'previously unknown post',
          }.with_indifferent_access
        end

        before do
          stub_request(:get, 'https://b.example.com/unknown-quoted')
            .to_return(status: 200, body: quoted_object.to_json, headers: { 'Content-Type': 'application/activity+json' })
        end

        it 'fetches the quoted post and updates the status' do
          expect { subject.call(quote, approval_uri_arg, fetchable_quoted_uri: 'https://b.example.com/unknown-quoted') }
            .to change(quote, :state).to('accepted')

          expect(a_request(:get, approval_uri))
            .to have_been_made.once

          expect(quote.reload.quoted_status.content).to eq 'previously unknown post'
        end
      end

      context 'with a valid activity for a post that cannot be fetched but is inlined' do
        let(:quoted_status) { nil }

        let(:approval_interaction_target) do
          {
            type: 'Note',
            id: 'https://b.example.com/unknown-quoted',
            to: 'https://www.w3.org/ns/activitystreams#Public',
            attributedTo: ActivityPub::TagManager.instance.uri_for(quoted_account),
            content: 'previously unknown post',
          }
        end

        before do
          stub_request(:get, 'https://b.example.com/unknown-quoted')
            .to_return(status: 404)
        end

        it 'does not import the inlined post nor update the status' do
          expect { subject.call(quote, approval_uri_arg, fetchable_quoted_uri: 'https://b.example.com/unknown-quoted') }
            .to not_change(quote, :state)
            .and not_change(quote, :quoted_status)
        end
      end

      context 'with a valid activity for a post whose server cannot be reached' do
        let(:quoted_status) { nil }

        let(:approval_interaction_target) { 'https://b.example.com/unknown-quoted' }

        before do
          stub_request(:get, 'https://b.example.com/unknown-quoted')
            .to_raise(HTTP::ConnectionError)
        end

        it 'raises the error so that it can be retried' do
          expect { subject.call(quote, approval_uri_arg, fetchable_quoted_uri: 'https://b.example.com/unknown-quoted') }
            .to raise_error(HTTP::ConnectionError)

          expect(quote.reload.state).to eq 'pending'
        end
      end

      context 'with a valid activity for a post known as a reblog' do
        let(:quoted_status) { nil }
        let(:reblog) { Fabricate(:status, account: quoted_account, reblog: Fabricate(:status), uri: 'https://b.example.com/reblog') }

        let(:approval_interaction_target) { reblog.uri }

        it 'does not quote the reblog' do
          expect { subject.call(quote, approval_uri_arg, fetchable_quoted_uri: reblog.uri) }
            .to not_change(quote, :state)

          expect(quote.reload.quoted_status).to be_nil
        end
      end

      context 'with a valid activity for a private post of the quoted account' do
        let(:quoted_status) { nil }
        let(:private_status) { Fabricate(:status, account: quoted_account, visibility: :private, uri: 'https://b.example.com/private') }

        let(:approval_interaction_target) { private_status.uri }

        it 'does not accept the quote' do
          expect { subject.call(quote, approval_uri_arg, fetchable_quoted_uri: private_status.uri) }
            .to not_change(quote, :state)

          expect(quote.reload.quoted_status).to be_nil
        end
      end

      context 'with an approval that cannot be fetched because of a temporary error' do
        before do
          stub_request(:get, approval_uri)
            .to_return(status: 503)
        end

        it 'raises an error instead of rejecting the quote' do
          expect { subject.call(quote, approval_uri_arg) }
            .to raise_error(Mastodon::UnexpectedResponseError)

          expect(quote.reload.state).to eq 'pending'
        end
      end

      context 'with an approval served through a redirect' do
        before do
          stub_request(:get, approval_uri)
            .to_return(status: 302, headers: { 'Location': 'https://b.example.com/approvals/elsewhere' })
        end

        it 'does not follow the redirect and rejects the quote for good' do
          expect { subject.call(quote, approval_uri_arg) }
            .to change(quote, :state).to('rejected')

          expect(a_request(:get, 'https://b.example.com/approvals/elsewhere')).to_not have_been_made
        end
      end

      context 'with a valid activity for already-fetched posts, with a pre-fetched approval' do
        it 'updates the status without fetching the activity' do
          expect { subject.call(quote, approval_uri_arg, prefetched_approval: JSON.generate(json)) }
            .to change(quote, :state).to('accepted')

          expect(a_request(:get, approval_uri))
            .to_not have_been_made
        end
      end

      context 'with an approval document which is not an object' do
        before do
          stub_request(:get, approval_uri)
            .to_return(status: 200, body: [json].to_json, headers: { 'Content-Type': 'application/activity+json' })
        end

        it 'rejects the quote' do
          expect { subject.call(quote, approval_uri_arg) }
            .to change(quote, :state).to('rejected')
        end
      end

      context 'with a pre-fetched approval which is not an object' do
        it 'rejects the quote' do
          expect { subject.call(quote, approval_uri_arg, prefetched_approval: JSON.generate([json])) }
            .to change(quote, :state).to('rejected')
        end
      end

      context 'with an unverifiable approval' do
        let(:approval_uri) { 'https://evil.com/approvals/1234' }

        it 'does not update the status' do
          expect { subject.call(quote, approval_uri_arg) }
            .to_not change(quote, :state)
        end
      end

      context 'with an invalid approval document because of a mismatched ID' do
        let(:approval_id) { 'https://evil.com/approvals/1234' }

        it 'does not accept the quote' do
          # NOTE: maybe we want to skip that instead of rejecting it?
          expect { subject.call(quote, approval_uri_arg) }
            .to change(quote, :state).to('rejected')
        end
      end

      context 'with an approval attributed to several accounts' do
        let(:approval_attributed_to) { [ActivityPub::TagManager.instance.uri_for(quoted_account), 'https://b.example.com/users/mallory'] }

        it 'uses the first one' do
          expect { subject.call(quote, approval_uri_arg) }
            .to change(quote, :state).to('accepted')
        end
      end

      context 'with an approval attributed to something else than an URI' do
        let(:approval_attributed_to) { 1234 }

        it 'does not update the status' do
          expect { subject.call(quote, approval_uri_arg) }
            .to_not change(quote, :state)
        end
      end

      context 'with an approval from the wrong account' do
        let(:approval_attributed_to) { ActivityPub::TagManager.instance.uri_for(Fabricate(:account, domain: 'b.example.com', uri: 'https://b.example.com/users/mallory')) }

        it 'does not update the status' do
          expect { subject.call(quote, approval_uri_arg) }
            .to_not change(quote, :state)
        end
      end

      context 'with an approval for the wrong quoted post' do
        let(:approval_interaction_target) { ActivityPub::TagManager.instance.uri_for(Fabricate(:status, account: quoted_account)) }

        it 'does not update the status' do
          expect { subject.call(quote, approval_uri_arg) }
            .to_not change(quote, :state)
        end
      end

      context 'with an approval for the wrong quote post' do
        let(:approval_interacting_object) { ActivityPub::TagManager.instance.uri_for(Fabricate(:status, account: account)) }

        it 'does not update the status' do
          expect { subject.call(quote, approval_uri_arg) }
            .to_not change(quote, :state)
        end
      end

      context 'with an approval of the wrong type' do
        let(:approval_type) { 'ReplyAuthorization' }

        it 'does not update the status' do
          expect { subject.call(quote, approval_uri_arg) }
            .to_not change(quote, :state)
        end
      end
    end

    context 'with fast-track authorizations' do
      let(:approval_uri) { nil }

      context 'without any fast-track condition' do
        it 'does not update the status' do
          expect { subject.call(quote, approval_uri_arg) }
            .to_not change(quote, :state)
        end
      end

      context 'when the account and the quoted account are the same' do
        let(:quoted_account) { account }

        it 'updates the status' do
          expect { subject.call(quote, approval_uri_arg) }
            .to change(quote, :state).to('accepted')
        end
      end

      context 'when the quoted post cannot be fetched because of a temporary error' do
        let(:quoted_status) { nil }

        before do
          stub_request(:get, 'https://b.example.com/unknown-quoted')
            .to_raise(HTTP::ConnectionError)
        end

        it 'raises the error so that it can be retried' do
          expect { subject.call(quote, approval_uri_arg, fetchable_quoted_uri: 'https://b.example.com/unknown-quoted') }
            .to raise_error(HTTP::ConnectionError)

          expect(quote.reload.state).to eq 'pending'
        end
      end

      context 'when the server of the quoted post answers with a server error' do
        let(:quoted_status) { nil }

        before do
          stub_request(:get, 'https://b.example.com/unknown-quoted')
            .to_return(status: 503)
        end

        it 'raises the error so that it can be retried' do
          expect { subject.call(quote, approval_uri_arg, fetchable_quoted_uri: 'https://b.example.com/unknown-quoted') }
            .to raise_error(Mastodon::UnexpectedResponseError)

          expect(quote.reload.state).to eq 'pending'
        end
      end

      context 'when the quoted post is served through a redirect' do
        let(:quoted_status) { nil }

        before do
          stub_request(:get, 'https://b.example.com/unknown-quoted')
            .to_return(status: 301, headers: { 'Location': 'https://b.example.com/elsewhere' })
        end

        it 'does not retry' do
          expect { subject.call(quote, approval_uri_arg, fetchable_quoted_uri: 'https://b.example.com/unknown-quoted') }
            .to_not raise_error

          expect(quote.reload).to have_attributes(state: 'pending', quoted_status: nil)
        end
      end

      context 'when the account is mentioned by the quoted post' do
        before do
          quoted_status.mentions << Mention.new(account: account)
        end

        it 'does not update the status' do
          expect { subject.call(quote, approval_uri_arg) }
            .to_not change(quote, :state).from('pending')
        end
      end
    end
  end

  context 'when approval URI is passed as argument' do
    let(:approval_uri_arg) { approval_uri }
    let(:approval_uri_record) { nil }

    it_behaves_like 'common behavior'
  end

  context 'when approval URI is stored in the record (legacy)' do
    let(:approval_uri_arg) { nil }
    let(:approval_uri_record) { approval_uri }

    it_behaves_like 'common behavior'
  end
end
