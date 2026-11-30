# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActivityPub::Activity::QuoteRequest do
  let(:sender)    { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/actor', inbox_url: 'https://example.com/actor/inbox') }
  let(:recipient) { Fabricate(:account) }
  let(:quote_policy) { 0 }
  let(:quoted_post) { Fabricate(:status, account: recipient, quote_approval_policy: quote_policy) }
  let(:request_uri) { 'https://example.com/missing-ui' }
  let(:quoted_uri) { ActivityPub::TagManager.instance.uri_for(quoted_post) }
  let(:instrument) { 'https://example.com/unknown-status' }

  let(:json) do
    {
      '@context': [
        'https://www.w3.org/ns/activitystreams',
        {
          QuoteRequest: 'https://w3id.org/fep/044f#QuoteRequest',
        },
      ],
      id: request_uri,
      type: 'QuoteRequest',
      actor: ActivityPub::TagManager.instance.uri_for(sender),
      object: quoted_uri,
      instrument: instrument,
    }.deep_stringify_keys
  end

  let(:status_json) do
    {
      '@context': [
        'https://www.w3.org/ns/activitystreams',
        {
          quote: {
            '@id': 'https://w3id.org/fep/044f#quote',
            '@type': '@id',
          },
          quoteAuthorization: {
            '@id': 'https://w3id.org/fep/044f#quoteAuthorization',
            '@type': '@id',
          },
        },
      ],
      id: 'https://example.com/unknown-status',
      type: 'Note',
      summary: 'Show more',
      content: 'Hello universe',
      to: 'https://www.w3.org/ns/activitystreams#Public',
      quote: ActivityPub::TagManager.instance.uri_for(quoted_post),
      attributedTo: ActivityPub::TagManager.instance.uri_for(sender),
    }.deep_stringify_keys
  end

  let(:public_policy) { InteractionPolicy::POLICY_FLAGS[:public] << 16 }
  let(:followers_policy) { InteractionPolicy::POLICY_FLAGS[:followers] << 16 }

  def sent_activity_of_type(type, with_inlined_instrument: false)
    satisfying do |body|
      outgoing_json = JSON.parse(body)
      keys = with_inlined_instrument ? %w(type id actor object) : %w(type id actor object instrument)

      outgoing_json['type'] == type &&
        outgoing_json['actor'] == ActivityPub::TagManager.instance.uri_for(recipient) &&
        keys.all? { |key| json[key] == outgoing_json['object'][key] } &&
        (!with_inlined_instrument || json['instrument']['id'] == outgoing_json['object']['instrument'])
    end
  end

  def a_remote_quoting_post
    Fabricate(:status, account: sender, uri: 'https://example.com/unknown-status', quote: Quote.new(quoted_status: quoted_post, state: :pending))
  end

  describe '#perform' do
    subject { described_class.new(json, sender) }

    before do
      allow(ActivityPub::DeliveryWorker).to receive(:perform_async)
    end

    it 'is built by the activity factory' do
      expect(ActivityPub::Activity.factory(json, sender)).to be_a described_class
    end

    context 'when trying to quote an unknown status' do
      let(:quoted_uri) { 'https://example.com/statuses/1234' }

      it 'does not send anything' do
        subject.perform

        expect(ActivityPub::DeliveryWorker).to_not have_received(:perform_async)
      end
    end

    context 'when the request is not from the host of the actor' do
      let(:request_uri) { 'https://other.example/missing-ui' }
      let(:quote_policy) { public_policy }

      it 'does not send anything' do
        subject.perform

        expect(ActivityPub::DeliveryWorker).to_not have_received(:perform_async)
      end
    end

    context 'when trying to quote a followers-only local status' do
      let(:quoted_post) { Fabricate(:status, account: recipient, visibility: :private) }

      it 'does not send anything' do
        subject.perform

        expect(ActivityPub::DeliveryWorker).to_not have_received(:perform_async)
      end
    end

    context 'when trying to quote a reblog' do
      let(:quoted_post) { Fabricate(:status, account: recipient, reblog: Fabricate(:status, quote_approval_policy: public_policy)) }

      it 'does not send anything' do
        subject.perform

        expect(ActivityPub::DeliveryWorker).to_not have_received(:perform_async)
      end
    end

    context 'when trying to quote an unquotable local status' do
      it 'sends a Reject activity' do
        subject.perform

        expect(ActivityPub::DeliveryWorker).to have_received(:perform_async).with(sent_activity_of_type('Reject'), recipient.id, sender.inbox_url)
      end

      context 'when the quoting post is already known' do
        let!(:status) { a_remote_quoting_post }

        it 'marks the quote as rejected and sends a Reject activity' do
          subject.perform

          expect(status.quote.reload).to be_rejected
          expect(ActivityPub::DeliveryWorker).to have_received(:perform_async).with(sent_activity_of_type('Reject'), recipient.id, sender.inbox_url)
        end
      end
    end

    context 'when trying to quote an unquotable local status with an inlined instrument' do
      let(:instrument) { status_json.without('@context') }

      it 'sends a Reject activity' do
        subject.perform

        expect(ActivityPub::DeliveryWorker).to have_received(:perform_async).with(sent_activity_of_type('Reject', with_inlined_instrument: true), recipient.id, sender.inbox_url)
      end
    end

    context 'when the author of the quoted status blocks the requester' do
      let(:quote_policy) { public_policy }

      before { recipient.block!(sender) }

      it 'sends a Reject activity' do
        subject.perform

        expect(ActivityPub::DeliveryWorker).to have_received(:perform_async).with(sent_activity_of_type('Reject'), recipient.id, sender.inbox_url)
      end
    end

    context 'when the quoting post cannot be obtained yet' do
      let(:quote_policy) { public_policy }

      before do
        allow(ActivityPub::FetchRemoteStatusService).to receive(:new).and_return(instance_double(ActivityPub::FetchRemoteStatusService, call: nil))
      end

      it 'raises so that the request is retried' do
        expect { subject.perform }.to raise_error(Mastodon::RaceConditionError)
        expect(ActivityPub::DeliveryWorker).to_not have_received(:perform_async)
      end
    end

    context 'when trying to quote a quotable local status' do
      let(:quote_policy) { public_policy }

      before do
        stub_request(:get, 'https://example.com/unknown-status').to_return(status: 200, body: status_json.to_json, headers: { 'Content-Type': 'application/activity+json' })
      end

      it 'accepts the quote and sends an Accept activity' do
        expect { subject.perform }
          .to change { quoted_post.reload.quotes.accepted.count }.by(1)

        quote = quoted_post.quotes.accepted.first
        expect(quote.activity_uri).to eq request_uri
        expect(ActivityPub::DeliveryWorker).to have_received(:perform_async).with(sent_activity_of_type('Accept'), recipient.id, sender.inbox_url)
        expect(ActivityPub::DeliveryWorker).to have_received(:perform_async).with(satisfying { |body| JSON.parse(body)['result'] == ActivityPub::TagManager.instance.approval_uri_for(quote) }, recipient.id, sender.inbox_url)
      end

      context 'when the author already revoked this quote' do
        before do
          status = Fabricate(:status, account: sender, uri: 'https://example.com/unknown-status')
          Fabricate(:quote, status: status, quoted_status: quoted_post, state: :revoked)
        end

        it 'keeps it revoked and sends a Reject activity' do
          subject.perform

          expect(quoted_post.quotes.find_by(status: Status.find_by(uri: 'https://example.com/unknown-status'))).to be_revoked
          expect(ActivityPub::DeliveryWorker).to have_received(:perform_async).with(sent_activity_of_type('Reject'), recipient.id, sender.inbox_url)
        end
      end

      it 'gives the quoted account access to the quoting post' do
        subject.perform

        quote = quoted_post.quotes.accepted.first
        expect(quote.status.mentions.find_by(account: recipient)).to be_silent
      end
    end

    context 'when trying to quote a quotable local status with an inlined instrument' do
      let(:instrument) { status_json.without('@context') }
      let(:quote_policy) { public_policy }

      it 'accepts the quote and sends an Accept activity' do
        expect { subject.perform }
          .to change { quoted_post.reload.quotes.accepted.count }.by(1)

        expect(ActivityPub::DeliveryWorker).to have_received(:perform_async).with(sent_activity_of_type('Accept', with_inlined_instrument: true), recipient.id, sender.inbox_url)
      end
    end

    context 'when trying to quote a quotable local status with an inlined instrument from another host' do
      let(:instrument) { status_json.without('@context').merge('id' => 'https://other.example/unknown-status') }
      let(:quote_policy) { public_policy }

      before do
        stub_request(:get, 'https://other.example/unknown-status').to_return(status: 404)
      end

      it 'does not trust the inlined instrument' do
        subject.perform

        expect(quoted_post.reload.quotes.count).to eq 0
        expect(ActivityPub::DeliveryWorker).to_not have_received(:perform_async)
      end
    end

    context 'when the quoting post arrived before the request' do
      let(:quote_policy) { public_policy }
      let!(:status) { a_remote_quoting_post }

      it 'accepts the quote and sends an Accept activity' do
        subject.perform

        expect(status.quote.reload).to be_accepted
        expect(ActivityPub::DeliveryWorker).to have_received(:perform_async).with(sent_activity_of_type('Accept'), recipient.id, sender.inbox_url)
      end
    end

    context 'when the quote is accepted, for a recipient with a user' do
      let(:recipient) { Fabricate(:user).account }
      let(:quote_policy) { public_policy }
      let!(:status) { a_remote_quoting_post }

      it 'notifies the recipient once' do
        subject.perform
        subject.perform

        notifications = Notification.where(account: recipient, type: 'quote')
        expect(notifications.count).to eq 1
        expect(notifications.first).to have_attributes(activity: status.quote, from_account_id: sender.id)
      end
    end

    context 'when the quoting post arrived but its quote is not linked to the quoted post yet' do
      let(:quote_policy) { public_policy }
      let!(:status) { Fabricate(:status, account: sender, uri: 'https://example.com/unknown-status', quote: Quote.new(quoted_status: nil, state: :pending)) }

      it 'raises so that the request is retried, without answering it' do
        expect { subject.perform }.to raise_error(Mastodon::RaceConditionError)
        expect(ActivityPub::DeliveryWorker).to_not have_received(:perform_async)
      end

      it 'accepts the quote once it is linked' do
        expect { subject.perform }.to raise_error(Mastodon::RaceConditionError)

        status.quote.update!(quoted_status: quoted_post)
        subject.perform

        expect(status.quote.reload).to be_accepted
        expect(ActivityPub::DeliveryWorker).to have_received(:perform_async).with(sent_activity_of_type('Accept'), recipient.id, sender.inbox_url)
      end
    end

    context 'when an older quoting post of the requester has no linked quote' do
      let(:quote_policy) { public_policy }

      before { Fabricate(:status, account: sender, uri: 'https://example.com/unknown-status', created_at: 1.hour.ago, quote: Quote.new(quoted_status: nil, state: :pending)) }

      it 'ignores the request instead of retrying it' do
        expect { subject.perform }.to_not raise_error
        expect(ActivityPub::DeliveryWorker).to_not have_received(:perform_async)
      end
    end

    context 'when the quoting post arrived but its quote is not created yet' do
      let(:quote_policy) { public_policy }

      before { Fabricate(:status, account: sender, uri: 'https://example.com/unknown-status') }

      it 'raises so that the request is retried, without answering it' do
        expect { subject.perform }.to raise_error(Mastodon::RaceConditionError)
        expect(ActivityPub::DeliveryWorker).to_not have_received(:perform_async)
      end
    end

    context 'when the instrument is a post of someone else without a linked quote' do
      let(:quote_policy) { public_policy }
      let!(:status) { Fabricate(:status, account: Fabricate(:account, domain: 'example.com'), uri: 'https://example.com/unknown-status', quote: Quote.new(quoted_status: nil, state: :pending)) }

      it 'ignores the request' do
        expect { subject.perform }.to_not raise_error
        expect(ActivityPub::DeliveryWorker).to_not have_received(:perform_async)
      end
    end

    context 'when the inlined quoting post is being created at the same time' do
      let(:instrument) { status_json.without('@context') }
      let(:quote_policy) { public_policy }
      let(:fetch_service) { instance_double(ActivityPub::FetchRemoteStatusService) }

      before do
        allow(ActivityPub::FetchRemoteStatusService).to receive(:new).and_return(fetch_service)
      end

      context 'when the post has been saved by the other process' do
        before do
          allow(fetch_service).to receive(:call) do
            a_remote_quoting_post
            raise ActiveRecord::RecordInvalid, Status.new.tap { |status| status.errors.add(:uri, :taken) }
          end
        end

        it 'accepts the quote of the saved post' do
          subject.perform

          expect(Status.find_by(uri: 'https://example.com/unknown-status').quote.reload).to be_accepted
          expect(ActivityPub::DeliveryWorker).to have_received(:perform_async).with(sent_activity_of_type('Accept', with_inlined_instrument: true), recipient.id, sender.inbox_url)
        end
      end

      context 'when the post is not saved yet' do
        before do
          allow(fetch_service).to receive(:call).and_raise(ActiveRecord::RecordNotUnique)
        end

        it 'raises so that the request is retried' do
          expect { subject.perform }.to raise_error(Mastodon::RaceConditionError)
          expect(ActivityPub::DeliveryWorker).to_not have_received(:perform_async)
        end
      end
    end

    context 'when the instrument is a post of someone else' do
      let(:quote_policy) { public_policy }
      let!(:status) { Fabricate(:status, account: Fabricate(:account, domain: 'example.com'), uri: 'https://example.com/unknown-status', quote: Quote.new(quoted_status: quoted_post, state: :pending)) }

      it 'does not accept the quote' do
        subject.perform

        expect(status.quote.reload).to be_pending
        expect(ActivityPub::DeliveryWorker).to_not have_received(:perform_async)
      end
    end

    context 'when the instrument quotes another post' do
      let(:quote_policy) { public_policy }
      let!(:status) { Fabricate(:status, account: sender, uri: 'https://example.com/unknown-status', quote: Quote.new(quoted_status: Fabricate(:status, quote_approval_policy: public_policy), state: :pending)) }

      it 'does not accept the quote' do
        subject.perform

        expect(status.quote.reload).to be_pending
        expect(ActivityPub::DeliveryWorker).to_not have_received(:perform_async)
      end
    end

    context 'when the quote has already been accepted' do
      let(:quote_policy) { public_policy }
      let(:request_uri) { 'https://example.com/missing-ui/again' }
      let!(:status) { Fabricate(:status, account: sender, uri: 'https://example.com/unknown-status', quote: Quote.new(quoted_status: quoted_post, state: :accepted, activity_uri: 'https://example.com/missing-ui')) }

      before { allow(DistributionWorker).to receive(:perform_async) }

      it 'sends the Accept activity again, answering the new request' do
        subject.perform

        expect(ActivityPub::DeliveryWorker).to have_received(:perform_async).with(sent_activity_of_type('Accept'), recipient.id, sender.inbox_url)
      end

      it 'neither updates the quote nor distributes the quoting post again' do
        expect { subject.perform }
          .to_not(change { status.quote.reload.updated_at })

        expect(status.quote.activity_uri).to eq 'https://example.com/missing-ui'
        expect(DistributionWorker).to_not have_received(:perform_async)
      end
    end

    context 'when the policy refuses a quote which has been accepted before' do
      let!(:status) { Fabricate(:status, account: sender, uri: 'https://example.com/unknown-status', quote: Quote.new(quoted_status: quoted_post, state: :accepted)) }

      before do
        sender.update!(protocol: :activitypub)
        stub_request(:post, sender.inbox_url).to_return(status: 200)
        allow(ActivityPub::DeliveryWorker).to receive(:push_bulk).and_call_original
      end

      it 'revokes the quote, deletes its authorization and sends a Reject activity' do
        subject.perform

        expect(status.quote.reload).to be_revoked
        expect(ActivityPub::DeliveryWorker).to have_received(:push_bulk).with([sender.inbox_url])
        expect(ActivityPub::DeliveryWorker).to have_received(:perform_async).with(sent_activity_of_type('Reject'), recipient.id, sender.inbox_url)
      end
    end

    context 'when the server reused the id of the request of another quote' do
      let(:quote_policy) { public_policy }
      let!(:status) { a_remote_quoting_post }
      let!(:other_quote) { Fabricate(:quote, quoted_status: Fabricate(:status, account: recipient, quote_approval_policy: public_policy), state: :accepted, activity_uri: request_uri) }

      it 'accepts the quote without taking over the id' do
        expect { subject.perform }.to_not raise_error

        expect(status.quote.reload).to have_attributes(state: 'accepted', activity_uri: nil)
        expect(other_quote.reload.activity_uri).to eq request_uri
        expect(ActivityPub::DeliveryWorker).to have_received(:perform_async).with(sent_activity_of_type('Accept'), recipient.id, sender.inbox_url)
      end
    end

    context 'when only followers can quote the local status' do
      let(:quote_policy) { followers_policy }
      let!(:status) { a_remote_quoting_post }

      context 'when the requester follows the author' do
        before { sender.follow!(recipient) }

        it 'accepts the quote' do
          subject.perform

          expect(status.quote.reload).to be_accepted
          expect(ActivityPub::DeliveryWorker).to have_received(:perform_async).with(sent_activity_of_type('Accept'), recipient.id, sender.inbox_url)
        end
      end

      context 'when the requester does not follow the author' do
        it 'rejects the quote' do
          subject.perform

          expect(status.quote.reload).to be_rejected
          expect(ActivityPub::DeliveryWorker).to have_received(:perform_async).with(sent_activity_of_type('Reject'), recipient.id, sender.inbox_url)
        end
      end
    end
  end
end
