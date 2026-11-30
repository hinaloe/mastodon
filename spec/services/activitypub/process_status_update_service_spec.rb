require 'rails_helper'

def poll_option_json(name, votes)
  { type: 'Note', name: name, replies: { type: 'Collection', totalItems: votes } }
end

RSpec.describe ActivityPub::ProcessStatusUpdateService, type: :service do
  let!(:status) { Fabricate(:status, text: 'Hello world', account: Fabricate(:account, domain: 'example.com')) }

  let(:alice) { Fabricate(:account) }
  let(:bob) { Fabricate(:account) }

  let(:mentions) { [] }
  let(:tags) { [] }
  let(:media_attachments) { [] }

  before do
    mentions.each { |a| Fabricate(:mention, status: status, account: a) }
    tags.each { |t| status.tags << t }
    media_attachments.each { |m| status.media_attachments << m }
  end

  let(:payload) do
    {
      '@context': 'https://www.w3.org/ns/activitystreams',
      id: 'foo',
      type: 'Note',
      summary: 'Show more',
      content: 'Hello universe',
      updated: '2021-09-08T22:39:25Z',
      tag: [
        { type: 'Hashtag', name: 'hoge' },
        { type: 'Mention', href: ActivityPub::TagManager.instance.uri_for(alice) },
      ],
    }
  end

  let(:json) { Oj.load(Oj.dump(payload)) }

  subject { described_class.new }

  describe '#call' do
    it 'updates text' do
      subject.call(status, json)
      expect(status.reload.text).to eq 'Hello universe'
    end

    it 'updates content warning' do
      subject.call(status, json)
      expect(status.reload.spoiler_text).to eq 'Show more'
    end

    context 'when the quote policy changes in an edit' do
      let(:payload) do
        {
          '@context': 'https://www.w3.org/ns/activitystreams',
          id: 'foo',
          type: 'Note',
          content: 'Hello universe',
          updated: '2021-09-08T22:39:25Z',
          interactionPolicy: { canQuote: { automaticApproval: 'https://www.w3.org/ns/activitystreams#Public' } },
        }
      end

      it 'updates who can quote the post' do
        subject.call(status, json)

        expect(status.reload.quote_approval_policy).to eq InteractionPolicy::POLICY_FLAGS[:public] << 16
      end
    end

    context 'when only the quote policy changes, without an edit' do
      let(:payload) do
        {
          '@context': 'https://www.w3.org/ns/activitystreams',
          id: 'foo',
          type: 'Note',
          content: 'Hello world',
          interactionPolicy: { canQuote: { automaticApproval: [status.account.followers_url], manualApproval: 'https://www.w3.org/ns/activitystreams#Public' } },
        }
      end

      before { status.account.update!(followers_url: 'https://example.com/users/foo/followers') }

      it 'updates who can quote the post without recording an edit' do
        subject.call(status, json)

        expect(status.reload.quote_approval_policy).to eq((InteractionPolicy::POLICY_FLAGS[:followers] << 16) | InteractionPolicy::POLICY_FLAGS[:public])
        expect(status.edited_at).to be_nil
        expect(status.edits).to be_empty
      end
    end

    context 'when the changes are only in sanitized-out HTML' do
      let!(:status) { Fabricate(:status, text: '<p>Hello world <a href="https://joinmastodon.org" rel="nofollow">joinmastodon.org</a></p>', account: Fabricate(:account, domain: 'example.com')) }

      let(:payload) do
        {
          '@context': 'https://www.w3.org/ns/activitystreams',
          id: 'foo',
          type: 'Note',
          updated: '2021-09-08T22:39:25Z',
          content: '<p>Hello world <a href="https://joinmastodon.org" rel="noreferrer">joinmastodon.org</a></p>',
        }
      end

      before do
        subject.call(status, json)
      end

      it 'does not create any edits' do
        expect(status.reload.edits).to be_empty
      end

      it 'does not mark status as edited' do
        expect(status.edited?).to be false
      end
    end

    context 'when the status has not been explicitly edited' do
      let(:payload) do
        {
          '@context': 'https://www.w3.org/ns/activitystreams',
          id: 'foo',
          type: 'Note',
          content: 'Updated text',
        }
      end

      before do
        subject.call(status, json)
      end

      it 'does not create any edits' do
        expect(status.reload.edits).to be_empty
      end

      it 'does not mark status as edited' do
        expect(status.reload.edited?).to be false
      end

      it 'does not update the text' do
        expect(status.reload.text).to eq 'Hello world'
      end
    end

    context 'when the status has not been explicitly edited and features a poll' do
      let(:account)    { Fabricate(:account, domain: 'example.com') }
      let!(:expiration) { 10.days.from_now.utc }
      let!(:status) do
        Fabricate(:status,
          text: 'Hello world',
          account: account,
          poll_attributes: {
            options: %w(Foo Bar),
            account: account,
            multiple: false,
            hide_totals: false,
            expires_at: expiration
          }
        )
      end

      let(:payload) do
        {
          '@context': 'https://www.w3.org/ns/activitystreams',
          id: 'https://example.com/foo',
          type: 'Question',
          content: 'Hello world',
          endTime: expiration.iso8601,
          oneOf: [
            poll_option_json('Foo', 4),
            poll_option_json('Bar', 3),
          ],
        }
      end

      before do
        subject.call(status, json)
      end

      it 'does not create any edits' do
        expect(status.reload.edits).to be_empty
      end

      it 'does not mark status as edited' do
        expect(status.reload.edited?).to be false
      end

      it 'does not update the text' do
        expect(status.reload.text).to eq 'Hello world'
      end

      it 'updates tallies' do
        expect(status.poll.reload.cached_tallies).to eq [4, 3]
      end
    end

    context 'when the status changes a poll despite being not explicitly marked as updated' do
      let(:account)    { Fabricate(:account, domain: 'example.com') }
      let!(:expiration) { 10.days.from_now.utc }
      let!(:status) do
        Fabricate(:status,
          text: 'Hello world',
          account: account,
          poll_attributes: {
            options: %w(Foo Bar),
            account: account,
            multiple: false,
            hide_totals: false,
            expires_at: expiration
          }
        )
      end

      let(:payload) do
        {
          '@context': 'https://www.w3.org/ns/activitystreams',
          id: 'https://example.com/foo',
          type: 'Question',
          content: 'Hello world',
          endTime: expiration.iso8601,
          oneOf: [
            poll_option_json('Foo', 4),
            poll_option_json('Bar', 3),
            poll_option_json('Baz', 3),
          ],
        }
      end

      before do
        subject.call(status, json)
      end

      it 'does not create any edits' do
        expect(status.reload.edits).to be_empty
      end

      it 'does not mark status as edited' do
        expect(status.reload.edited?).to be false
      end

      it 'does not update the text' do
        expect(status.reload.text).to eq 'Hello world'
      end

      it 'does not update tallies' do
        expect(status.poll.reload.cached_tallies).to eq [0, 0]
      end
    end

    context 'when receiving an edit older than the latest processed' do
      before do
        status.snapshot!(at_time: status.created_at, rate_limit: false)
        status.update!(text: 'Hello newer world', edited_at: Time.now.utc)
        status.snapshot!(rate_limit: false)
      end

      it 'does not create any edits' do
        expect { subject.call(status, json) }.not_to change { status.reload.edits.pluck(&:id) }
      end

      it 'does not update the text, spoiler_text or edited_at' do
        expect { subject.call(status, json) }.not_to change { s = status.reload; [s.text, s.spoiler_text, s.edited_at] }
      end
    end

    context 'with no changes at all' do
      let(:payload) do
        {
          '@context': 'https://www.w3.org/ns/activitystreams',
          id: 'foo',
          type: 'Note',
          content: 'Hello world',
        }
      end

      before do
        subject.call(status, json)
      end

      it 'does not create any edits' do
        expect(status.reload.edits).to be_empty
      end

      it 'does not mark status as edited' do
        expect(status.edited?).to be false
      end
    end

    context 'with no changes and originally with no ordered_media_attachment_ids' do
      let(:payload) do
        {
          '@context': 'https://www.w3.org/ns/activitystreams',
          id: 'foo',
          type: 'Note',
          content: 'Hello world',
        }
      end

      before do
        status.update(ordered_media_attachment_ids: nil)
        subject.call(status, json)
      end

      it 'does not create any edits' do
        expect(status.reload.edits).to be_empty
      end

      it 'does not mark status as edited' do
        expect(status.edited?).to be false
      end
    end

    context 'originally without tags' do
      before do
        subject.call(status, json)
      end

      it 'updates tags' do
        expect(status.tags.reload.map(&:name)).to eq %w(hoge)
      end
    end

    context 'originally with tags' do
      let(:tags) { [Fabricate(:tag, name: 'test'), Fabricate(:tag, name: 'foo')] }

      let(:payload) do
        {
          '@context': 'https://www.w3.org/ns/activitystreams',
          id: 'foo',
          type: 'Note',
          summary: 'Show more',
          content: 'Hello universe',
          updated: '2021-09-08T22:39:25Z',
          tag: [
            { type: 'Hashtag', name: 'foo' },
            { type: 'Hashtag', name: '#2024' },
          ],
        }
      end

      before do
        subject.call(status, json)
      end

      it 'updates tags, ignoring invalid ones' do
        expect(status.tags.reload.map(&:name)).to eq %w(foo)
      end
    end

    context 'originally without mentions' do
      before do
        subject.call(status, json)
      end

      it 'updates mentions' do
        expect(status.active_mentions.reload.map(&:account_id)).to eq [alice.id]
      end
    end

    context 'when adding a mention of an account on an unreachable server' do
      let(:unreachable_uri) { 'https://unreachable.example/actor' }

      around do |example|
        Sidekiq::Testing.fake! do
          example.run
          Sidekiq::Worker.clear_all
        end
      end

      let(:payload) do
        {
          '@context': 'https://www.w3.org/ns/activitystreams',
          id: 'foo',
          type: 'Note',
          content: 'Hello universe',
          updated: '2021-09-08T22:39:25Z',
          tag: [
            { type: 'Mention', href: ActivityPub::TagManager.instance.uri_for(alice) },
            { type: 'Mention', href: unreachable_uri },
          ],
        }
      end

      before do
        stub_request(:get, unreachable_uri).to_raise(HTTP::ConnectionError)
        subject.call(status, json)
      end

      it 'applies the edit and keeps the resolvable mentions' do
        expect(status.reload.text).to eq 'Hello universe'
        expect(status.active_mentions.reload.map(&:account_id)).to eq [alice.id]
      end

      it 'queues the unresolved mention to be resolved later' do
        expect(MentionResolveWorker).to have_enqueued_sidekiq_job(status.id, unreachable_uri, anything)
      end
    end

    context 'originally with mentions' do
      let(:mentions) { [alice, bob] }

      before do
        subject.call(status, json)
      end

      it 'updates mentions' do
        expect(status.active_mentions.reload.map(&:account_id)).to eq [alice.id]
      end
    end

    context 'when an expired poll with votes receives an implicit update' do
      let(:account) { Fabricate(:account, domain: 'example.com') }
      let!(:expiration) { 1.day.ago.utc }
      let!(:status) do
        Fabricate(:status,
          text: 'Hello world',
          account: account,
          poll_attributes: {
            options: %w(Foo Bar),
            account: account,
            multiple: false,
            hide_totals: false,
            expires_at: 10.days.from_now.utc,
          }
        )
      end

      let(:payload) do
        {
          '@context': 'https://www.w3.org/ns/activitystreams',
          id: 'https://example.com/foo',
          type: 'Question',
          content: 'Hello world',
          endTime: expiration.iso8601,
          oneOf: [
            poll_option_json('Foo', 4),
            poll_option_json('Bar', 3),
          ],
        }
      end

      before do
        Fabricate(:poll_vote, poll: status.poll, account: alice, choice: 0)
        status.poll.update_column(:expires_at, expiration)
        allow(PollExpirationNotifyWorker).to receive(:perform_at)
        subject.call(status, json)
      end

      it 'does not schedule expiration notifications again' do
        expect(PollExpirationNotifyWorker).to_not have_received(:perform_at)
      end
    end

    context 'when an edit has more than four media attachments' do
      before do
        stub_request(:get, %r{https://example.com/[0-9].png}).to_return(body: attachment_fixture('emojo.png'))
        subject.call(status, json)
      end

      let(:payload) do
        {
          '@context': 'https://www.w3.org/ns/activitystreams',
          id: 'foo',
          type: 'Note',
          content: 'Hello universe',
          updated: '2021-09-08T22:39:25Z',
          attachment: (1..5).map { |i| { type: 'Image', mediaType: 'image/png', url: "https://example.com/#{i}.png" } },
        }
      end

      it 'keeps the first four' do
        expect(status.reload.ordered_media_attachments.map(&:remote_url)).to eq (1..4).map { |i| "https://example.com/#{i}.png" }
      end
    end

    context 'originally without media attachments' do
      before do
        stub_request(:get, 'https://example.com/foo.png').to_return(body: attachment_fixture('emojo.png'))
        subject.call(status, json)
      end

      let(:payload) do
        {
          '@context': 'https://www.w3.org/ns/activitystreams',
          id: 'foo',
          type: 'Note',
          content: 'Hello universe',
          updated: '2021-09-08T22:39:25Z',
          attachment: [
            { type: 'Image', mediaType: 'image/png', url: 'https://example.com/foo.png' },
          ]
        }
      end

      it 'updates media attachments' do
        media_attachment = status.reload.ordered_media_attachments.first

        expect(media_attachment).to_not be_nil
        expect(media_attachment.remote_url).to eq 'https://example.com/foo.png'
      end

      it 'fetches the attachment' do
        expect(a_request(:get, 'https://example.com/foo.png')).to have_been_made
      end

      it 'records media change in edit' do
        expect(status.edits.reload.last.ordered_media_attachment_ids).to_not be_empty
      end
    end

    context 'originally with media attachments' do
      let(:media_attachments) { [Fabricate(:media_attachment, remote_url: 'https://example.com/foo.png'), Fabricate(:media_attachment, remote_url: 'https://example.com/unused.png')] }

      let(:payload) do
        {
          '@context': 'https://www.w3.org/ns/activitystreams',
          id: 'foo',
          type: 'Note',
          content: 'Hello universe',
          updated: '2021-09-08T22:39:25Z',
          attachment: [
            { type: 'Image', mediaType: 'image/png', url: 'https://example.com/foo.png', name: 'A picture' },
          ]
        }
      end

      before do
        allow(RedownloadMediaWorker).to receive(:perform_async)
        subject.call(status, json)
      end

      it 'updates the existing media attachment in-place' do
        media_attachment = status.media_attachments.reload.first

        expect(media_attachment).to_not be_nil
        expect(media_attachment.remote_url).to eq 'https://example.com/foo.png'
        expect(media_attachment.description).to eq 'A picture'
      end

      it 'does not queue redownload for the existing media attachment' do
        expect(RedownloadMediaWorker).to_not have_received(:perform_async)
      end

      it 'updates media attachments' do
        expect(status.ordered_media_attachments.map(&:remote_url)).to eq %w(https://example.com/foo.png)
      end

      it 'records media change in edit' do
        expect(status.edits.reload.last.ordered_media_attachment_ids).to_not be_empty
      end
    end

    context 'originally with a poll' do
      before do
        poll = Fabricate(:poll, status: status)
        status.update(preloadable_poll: poll)
        subject.call(status, json)
      end

      it 'removes poll' do
        expect(status.reload.poll).to eq nil
      end

      it 'records media change in edit' do
        expect(status.edits.reload.last.poll_options).to be_nil
      end
    end

    context 'originally without a poll' do
      let(:payload) do
        {
          '@context': 'https://www.w3.org/ns/activitystreams',
          id: 'foo',
          type: 'Question',
          content: 'Hello universe',
          updated: '2021-09-08T22:39:25Z',
          closed: true,
          oneOf: [
            { type: 'Note', name: 'Foo' },
            { type: 'Note', name: 'Bar' },
            { type: 'Note', name: 'Baz' },
          ],
        }
      end

      before do
        subject.call(status, json)
      end

      it 'creates a poll' do
        poll = status.reload.poll

        expect(poll).to_not be_nil
        expect(poll.options).to eq %w(Foo Bar Baz)
      end

      it 'records media change in edit' do
        expect(status.edits.reload.last.poll_options).to eq %w(Foo Bar Baz)
      end
    end

    it 'creates edit history' do
      subject.call(status, json)
      expect(status.edits.reload.map(&:text)).to eq ['Hello world', 'Hello universe']
    end

    it 'sets edited timestamp' do
      subject.call(status, json)
      expect(status.reload.edited_at.to_s).to eq '2021-09-08 22:39:25 UTC'
    end
  end

  describe 'quotes' do
    let!(:status) { Fabricate(:status, text: 'Hello world', uri: 'https://example.com/statuses/1234', account: Fabricate(:account, domain: 'example.com', uri: 'https://example.com/users/alice')) }
    let(:quoted_account) { Fabricate(:account, domain: 'quoted.example.com', uri: 'https://quoted.example.com/users/bob') }
    let(:quoted_status) { Fabricate(:status, account: quoted_account, uri: 'https://quoted.example.com/statuses/1') }
    let(:second_quoted_status) { Fabricate(:status, account: quoted_account, uri: 'https://quoted.example.com/statuses/2') }
    let(:approval_uri) { 'https://quoted.example.com/approvals/1' }
    let(:updated) { nil }

    let(:payload) do
      {
        '@context': [
          'https://www.w3.org/ns/activitystreams',
          {
            quote: { '@id': 'https://w3id.org/fep/044f#quote', '@type': '@id' },
            quoteAuthorization: { '@id': 'https://w3id.org/fep/044f#quoteAuthorization', '@type': '@id' },
          },
        ],
        id: 'https://example.com/statuses/1234',
        type: 'Note',
        content: 'Hello universe',
        updated: updated,
      }.merge(quote_attributes).compact
    end

    let(:quote_authorization_json) do
      {
        '@context': [
          'https://www.w3.org/ns/activitystreams',
          {
            QuoteAuthorization: 'https://w3id.org/fep/044f#QuoteAuthorization',
            gts: 'https://gotosocial.org/ns#',
            interactingObject: { '@id': 'gts:interactingObject', '@type': '@id' },
            interactionTarget: { '@id': 'gts:interactionTarget', '@type': '@id' },
          },
        ],
        type: 'QuoteAuthorization',
        id: approval_uri,
        attributedTo: quoted_account.uri,
        interactingObject: status.uri,
        interactionTarget: quoted_status.uri,
      }
    end

    before do
      stub_request(:get, approval_uri).to_return(headers: { 'Content-Type': 'application/activity+json' }, body: quote_authorization_json.to_json)
    end

    context 'when an accepted quote of a local post is updated with its authorization' do
      let(:local_quoted_status) { Fabricate(:status, account: Fabricate(:account), quote_approval_policy: InteractionPolicy::POLICY_FLAGS[:public] << 16) }
      let!(:quote) { Fabricate(:quote, status: status, quoted_status: local_quoted_status, state: :accepted) }
      let(:updated) { '2021-09-08T22:39:25Z' }
      let(:quote_attributes) { { quote: ActivityPub::TagManager.instance.uri_for(local_quoted_status), quoteAuthorization: ActivityPub::TagManager.instance.approval_uri_for(quote) } }

      it 'keeps the quote accepted' do
        subject.call(status, json)

        expect(quote.reload).to have_attributes(approval_uri: nil, state: 'accepted')
      end
    end

    context 'when an accepted quote of a local post is changed to quote another post' do
      let(:local_quoted_status) { Fabricate(:status, account: Fabricate(:account), quote_approval_policy: InteractionPolicy::POLICY_FLAGS[:public] << 16) }
      let!(:quote) { Fabricate(:quote, status: status, quoted_status: local_quoted_status, state: :accepted) }
      let(:updated) { '2021-09-08T22:39:25Z' }
      let(:quote_attributes) { { quote: quoted_status.uri, quoteAuthorization: approval_uri } }

      before do
        allow(RevokeQuoteService).to receive(:new).and_call_original
      end

      it 'drops the old quote without broadcasting a revocation, and verifies the new one' do
        subject.call(status, json)

        expect(RevokeQuoteService).to_not have_received(:new)
        expect(Quote.exists?(quote.id)).to be false
        expect(status.reload.quote).to have_attributes(quoted_status: quoted_status, approval_uri: approval_uri, state: 'accepted')
      end
    end

    context 'when an unverified quote adds an approval link through an implicit update' do
      let!(:quote) { Fabricate(:quote, status: status, quoted_status: quoted_status, approval_uri: nil) }
      let(:quote_attributes) { { quote: quoted_status.uri, quoteAuthorization: approval_uri } }

      it 'verifies the quote' do
        subject.call(status, json)

        expect(quote.reload).to have_attributes(approval_uri: approval_uri, state: 'accepted')
      end

      it 'distributes the post without notifying of an edit' do
        Sidekiq::Testing.fake! do
          subject.call(status, json)

          expect(DistributionWorker).to have_enqueued_sidekiq_job(status.id, { 'update' => true, 'skip_notifications' => true })
        ensure
          Sidekiq::Worker.clear_all
        end
      end
    end

    context 'when an unverified quote adds an approval link through an explicit update without other changes' do
      let!(:quote) { Fabricate(:quote, status: status, quoted_status: quoted_status, approval_uri: nil) }
      let(:updated) { '2021-09-08T22:39:25Z' }
      let(:payload) { super().merge(content: 'Hello world') }
      let(:quote_attributes) { { quote: quoted_status.uri, quoteAuthorization: approval_uri } }

      it 'distributes the post without notifying of an edit' do
        Sidekiq::Testing.fake! do
          subject.call(status, json)

          expect(quote.reload).to have_attributes(approval_uri: approval_uri, state: 'accepted')
          expect(DistributionWorker).to have_enqueued_sidekiq_job(status.id, { 'update' => true, 'skip_notifications' => true })
        ensure
          Sidekiq::Worker.clear_all
        end
      end
    end

    context 'when an unverified quote adds an approval link through an explicit update' do
      let!(:quote) { Fabricate(:quote, status: status, quoted_status: quoted_status, approval_uri: nil) }
      let(:updated) { '2021-09-08T22:39:25Z' }
      let(:quote_attributes) { { quote: quoted_status.uri, quoteAuthorization: approval_uri } }

      it 'verifies the quote' do
        subject.call(status, json)

        expect(quote.reload).to have_attributes(approval_uri: approval_uri, state: 'accepted')
      end
    end

    context 'when a verified quote removes its approval link through an explicit update' do
      let!(:quote) { Fabricate(:quote, status: status, quoted_status: quoted_status, approval_uri: approval_uri, state: :accepted) }
      let(:updated) { '2021-09-08T22:39:25Z' }
      let(:quote_attributes) { { quote: quoted_status.uri } }

      it 'unverifies the quote' do
        subject.call(status, json)

        expect(quote.reload).to have_attributes(approval_uri: nil, state: 'pending')
      end
    end

    context 'when the status adds a verifiable quote through an explicit update' do
      let(:updated) { '2021-09-08T22:39:25Z' }
      let(:quote_attributes) { { quote: quoted_status.uri, quoteAuthorization: approval_uri } }

      it 'adds a verified quote' do
        subject.call(status, json)

        expect(status.reload.quote).to have_attributes(quoted_status: quoted_status, approval_uri: approval_uri, state: 'accepted')
      end
    end

    context 'when the status adds a verifiable quote of a reblog through an explicit update' do
      let(:quoted_status) { Fabricate(:status, account: quoted_account, reblog: Fabricate(:status), uri: 'https://quoted.example.com/statuses/1') }
      let(:updated) { '2021-09-08T22:39:25Z' }
      let(:quote_attributes) { { quote: quoted_status.uri, quoteAuthorization: approval_uri } }

      it 'does not accept the quote' do
        subject.call(status, json)

        expect(status.reload.quote).to have_attributes(quoted_status: nil, approval_uri: nil, state: 'pending')
      end
    end

    context 'when the status adds an unverifiable quote through an implicit update' do
      let(:quote_attributes) { { quote: quoted_status.uri } }

      it 'does not add a quote' do
        subject.call(status, json)

        expect(status.reload.quote).to be_nil
      end
    end

    context 'when a quote of a deleted post is changed to quote an existing post through an explicit update' do
      let!(:quote) { Fabricate(:quote, status: status, quoted_status: nil, approval_uri: nil, state: :deleted) }
      let(:updated) { '2021-09-08T22:39:25Z' }
      let(:quote_attributes) { { quote: quoted_status.uri, quoteAuthorization: approval_uri } }

      it 'verifies the quote again' do
        subject.call(status, json)

        expect(status.reload.quote).to have_attributes(id: quote.id, quoted_status: quoted_status, approval_uri: approval_uri, state: 'accepted')
        expect(status.edited_at).to_not be_nil
      end
    end

    context 'when the verification of a quote added by an explicit update fails unexpectedly' do
      let(:updated) { '2021-09-08T22:39:25Z' }
      let(:quote_attributes) { { quote: quoted_status.uri, quoteAuthorization: approval_uri } }

      around do |example|
        Sidekiq::Testing.fake! do
          example.run
          Sidekiq::Worker.clear_all
        end
      end

      before do
        allow(ActivityPub::VerifyQuoteService).to receive(:new).and_return(instance_double(ActivityPub::VerifyQuoteService))
        allow(ActivityPub::VerifyQuoteService.new).to receive(:call).and_raise(TypeError)
      end

      it 'saves and distributes the edit' do
        subject.call(status, json)

        expect(status.reload).to have_attributes(text: 'Hello universe', edited_at: be_present)
        expect(status.quote).to have_attributes(state: 'pending')
        expect(DistributionWorker).to have_enqueued_sidekiq_job(status.id, { 'update' => true })
      end
    end

    context 'when an edited status receives an older version without update date' do
      let!(:quote) { Fabricate(:quote, status: status, quoted_status: quoted_status, approval_uri: approval_uri, state: :accepted) }
      let(:quote_attributes) { { quote: quoted_status.uri, quoteAuthorization: 'https://quoted.example.com/approvals/old' } }

      before do
        status.update!(edited_at: Time.utc(2021, 9, 8, 22, 39, 25))
      end

      it 'ignores the older version' do
        subject.call(status, json)

        expect(quote.reload).to have_attributes(approval_uri: approval_uri, state: 'accepted')
        expect(status.reload.text).to eq 'Hello world'
        expect(a_request(:get, 'https://quoted.example.com/approvals/old')).to_not have_been_made
      end
    end

    context 'when the status removes a verified quote through an implicit update' do
      let!(:quote) { Fabricate(:quote, status: status, quoted_status: quoted_status, approval_uri: approval_uri, state: :accepted) }
      let(:quote_attributes) { {} }

      it 'does not remove the quote' do
        subject.call(status, json)

        expect(status.reload.quote).to eq quote
      end
    end

    context 'when the status removes a verified quote through an explicit update' do
      let!(:quote) { Fabricate(:quote, status: status, quoted_status: quoted_status, approval_uri: approval_uri, state: :accepted) }
      let(:updated) { '2021-09-08T22:39:25Z' }
      let(:quote_attributes) { {} }

      it 'removes the quote' do
        subject.call(status, json)

        expect(status.reload.quote).to be_nil
        expect { quote.reload }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    context 'when the status swaps a verified quote with an unverifiable quote through an implicit update' do
      let!(:quote) { Fabricate(:quote, status: status, quoted_status: quoted_status, approval_uri: approval_uri, state: :accepted) }
      let(:quote_attributes) { { quote: second_quoted_status.uri, quoteAuthorization: approval_uri } }

      it 'does not change the quote' do
        subject.call(status, json)

        expect(status.reload.quote).to have_attributes(id: quote.id, quoted_status: quoted_status, state: 'accepted')
      end
    end

    context 'when the status swaps a verified quote with an ID-less Tombstone through an explicit update' do
      let!(:quote) { Fabricate(:quote, status: status, quoted_status: quoted_status, approval_uri: approval_uri, state: :accepted) }
      let(:updated) { '2021-09-08T22:39:25Z' }
      let(:quote_attributes) { { quote: { type: 'Tombstone' } } }

      it 'replaces the quote with a deleted one' do
        subject.call(status, json)

        expect(status.reload.quote).to have_attributes(quoted_status: nil, state: 'deleted')
        expect { quote.reload }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    context 'when the status swaps a verified quote with another verifiable quote through an explicit update' do
      let!(:quote) { Fabricate(:quote, status: status, quoted_status: quoted_status, approval_uri: approval_uri, state: :accepted) }
      let(:second_approval_uri) { 'https://quoted.example.com/approvals/2' }
      let(:updated) { '2021-09-08T22:39:25Z' }
      let(:quote_attributes) { { quote: second_quoted_status.uri, quoteAuthorization: second_approval_uri } }

      before do
        stub_request(:get, second_approval_uri).to_return(headers: { 'Content-Type': 'application/activity+json' }, body: quote_authorization_json.merge(id: second_approval_uri, interactionTarget: second_quoted_status.uri).to_json)
      end

      it 'replaces the quote with a verified one' do
        subject.call(status, json)

        expect(status.reload.quote).to have_attributes(quoted_status: second_quoted_status, approval_uri: second_approval_uri, state: 'accepted')
        expect { quote.reload }.to raise_error(ActiveRecord::RecordNotFound)
      end

      it 'records the change as an edit' do
        subject.call(status, json)

        expect(status.reload.edited_at).to_not be_nil
      end
    end
  end
end
