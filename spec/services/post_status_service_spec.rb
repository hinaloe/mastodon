require 'rails_helper'

RSpec.describe PostStatusService, type: :service do
  subject { PostStatusService.new }

  it 'creates a new status' do
    account = Fabricate(:account)
    text = "test status update"

    status = subject.call(account, text: text)

    expect(status).to be_persisted
    expect(status.text).to eq text
  end

  it 'creates a new response status' do
    in_reply_to_status = Fabricate(:status)
    account = Fabricate(:account)
    text = "test status update"

    status = subject.call(account, text: text, thread: in_reply_to_status)

    expect(status).to be_persisted
    expect(status.text).to eq text
    expect(status.thread).to eq in_reply_to_status
  end

  context 'when scheduling a status' do
    let!(:account)         { Fabricate(:account) }
    let!(:future)          { Time.now.utc + 2.hours }
    let!(:previous_status) { Fabricate(:status, account: account) }

    it 'schedules a status' do
      status = subject.call(account, text: 'Hi future!', scheduled_at: future)
      expect(status).to be_a ScheduledStatus
      expect(status.scheduled_at).to eq future
      expect(status.params['text']).to eq 'Hi future!'
    end

    it 'does not immediately create a status' do
      media = Fabricate(:media_attachment, account: account)
      status = subject.call(account, text: 'Hi future!', media_ids: [media.id], scheduled_at: future)

      expect(status).to be_a ScheduledStatus
      expect(status.scheduled_at).to eq future
      expect(status.params['text']).to eq 'Hi future!'
      expect(status.params['media_ids']).to eq [media.id]
      expect(media.reload.status).to be_nil
      expect(Status.where(text: 'Hi future!').exists?).to be_falsey
    end

    it 'does not change statuses count' do
      expect { subject.call(account, text: 'Hi future!', scheduled_at: future, thread: previous_status) }.not_to change { [account.statuses_count, previous_status.replies_count] }
    end
  end

  it 'creates response to the original status of boost' do
    boosted_status = Fabricate(:status)
    in_reply_to_status = Fabricate(:status, reblog: boosted_status)
    account = Fabricate(:account)
    text = "test status update"

    status = subject.call(account, text: text, thread: in_reply_to_status)

    expect(status).to be_persisted
    expect(status.text).to eq text
    expect(status.thread).to eq boosted_status
  end

  it 'creates a sensitive status' do
    status = create_status_with_options(sensitive: true)

    expect(status).to be_persisted
    expect(status).to be_sensitive
  end

  it 'creates a status with spoiler text' do
    spoiler_text = "spoiler text"

    status = create_status_with_options(spoiler_text: spoiler_text)

    expect(status).to be_persisted
    expect(status.spoiler_text).to eq spoiler_text
  end

  it 'creates a sensitive status when there is a CW but no text' do
    status = subject.call(Fabricate(:account), text: '', spoiler_text: 'foo')

    expect(status).to be_persisted
    expect(status).to be_sensitive
  end

  it 'creates a status with empty default spoiler text' do
    status = create_status_with_options(spoiler_text: nil)

    expect(status).to be_persisted
    expect(status.spoiler_text).to eq ''
  end

  it 'creates a status with the given visibility' do
    status = create_status_with_options(visibility: :private)

    expect(status).to be_persisted
    expect(status.visibility).to eq "private"
  end

  describe 'quote approval policy' do
    let(:public_policy) { InteractionPolicy::POLICY_FLAGS[:public] << 16 }
    let(:followers_policy) { InteractionPolicy::POLICY_FLAGS[:followers] << 16 }

    it 'lets anyone quote by default' do
      status = create_status_with_options

      expect(status.quote_approval_policy).to eq public_policy
    end

    it 'uses the default policy of the user' do
      account = Fabricate(:account)
      account.user.settings['default_quote_policy'] = 'followers'

      status = subject.call(account, text: 'test')

      expect(status.quote_approval_policy).to eq followers_policy
    end

    it 'uses the given policy over the default one' do
      status = create_status_with_options(quote_approval_policy: 'nobody')

      expect(status.quote_approval_policy).to eq 0
    end

    it 'does not let others quote followers-only posts' do
      status = create_status_with_options(visibility: 'private', quote_approval_policy: 'public')

      expect(status.quote_approval_policy).to eq 0
    end

    it 'does not let others quote direct posts' do
      status = create_status_with_options(visibility: 'direct', quote_approval_policy: 'public')

      expect(status.quote_approval_policy).to eq 0
    end

    it 'raises on an unknown policy' do
      expect { create_status_with_options(quote_approval_policy: 'everyone') }.to raise_error ActiveRecord::RecordInvalid
    end
  end

  describe 'quotes' do
    let(:account) { Fabricate(:account) }
    let(:public_policy) { InteractionPolicy::POLICY_FLAGS[:public] << 16 }

    context 'when quoting a remote post' do
      let(:quoted_account) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/users/alice', inbox_url: 'https://example.com/users/alice/inbox') }
      let(:quoted_status) { Fabricate(:status, account: quoted_account, uri: 'https://example.com/statuses/1') }

      before do
        allow(ActivityPub::QuoteRequestWorker).to receive(:perform_async)
      end

      it 'creates a pending quote and requests its approval' do
        status = subject.call(account, text: 'test', quoted_status: quoted_status)

        expect(status.quote).to have_attributes(quoted_status: quoted_status, state: 'pending', approval_uri: nil)
        expect(status.quote.activity_uri).to start_with("#{ActivityPub::TagManager.instance.uri_for(account)}/quote_requests/")
        expect(ActivityPub::QuoteRequestWorker).to have_received(:perform_async).with(status.quote.id)
      end

      it 'gives the quoted account access to the post' do
        status = subject.call(account, text: 'test', quoted_status: quoted_status, visibility: 'private')

        expect(status.mentions.find_by(account: quoted_account)).to have_attributes(silent: true)
      end

      it 'allows quotes with spoilers and no text' do
        status = subject.call(account, spoiler_text: 'test', quoted_status: quoted_status)

        expect(status).to be_persisted
        expect(status).to have_attributes(text: '', spoiler_text: 'test')
        expect(ActivityPub::QuoteRequestWorker).to have_received(:perform_async).with(status.quote.id)
      end

      it 'does not create a post quoting a private post of someone else' do
        quoted_status.update!(visibility: :private)

        expect { subject.call(account, text: 'test', quoted_status: quoted_status) }.to raise_error(ActiveRecord::RecordInvalid)
        expect(account.statuses.count).to eq 0
      end
    end

    context 'when quoting a local post' do
      let(:quoted_status) { Fabricate(:status, quote_approval_policy: public_policy) }

      it 'accepts the quote at once when the policy allows it' do
        status = subject.call(account, text: 'test', quoted_status: quoted_status)

        expect(status.quote).to have_attributes(quoted_status: quoted_status, state: 'accepted', activity_uri: nil)
      end

      it 'rejects the quote at once when the policy does not allow it' do
        quoted_status.update!(quote_approval_policy: 0)

        status = subject.call(account, text: 'test', quoted_status: quoted_status)

        expect(status.quote).to have_attributes(quoted_status: quoted_status, state: 'rejected')
      end

      it 'links to the quoted post in the content' do
        status = subject.call(account, text: 'test', quoted_status: quoted_status)

        expect(status.quote.quoted_status).to eq quoted_status
        expect(ActivityPub::NoteSerializer.new(status).content).to include('<p class="quote-inline">RE: ', ActivityPub::TagManager.instance.url_for(quoted_status))
      end

      it 'does not create a post quoting a reblog' do
        reblog = Fabricate(:status, reblog: quoted_status)

        expect { subject.call(account, text: 'test', quoted_status: reblog) }.to raise_error(ActiveRecord::RecordInvalid)
        expect(account.statuses.count).to eq 0
      end
    end

    it 'correctly downgrades visibility for private self-quotes' do
      quoted_status = Fabricate(:status, account: account, visibility: :private)

      status = subject.call(account, text: 'test', quoted_status: quoted_status)

      expect(status).to be_private_visibility
      expect(status.quote).to be_accepted
    end

    it 'correctly preserves visibility for private mentions self-quoting private posts' do
      quoted_status = Fabricate(:status, account: account, visibility: :private)

      status = subject.call(account, text: 'test', quoted_status: quoted_status, visibility: 'direct')

      expect(status).to be_direct_visibility
    end

    context 'with a private mention' do
      let(:quoted_account) { Fabricate(:account, username: 'alice') }
      let(:quoted_status) { Fabricate(:status, account: quoted_account, quote_approval_policy: public_policy) }

      it 'does not quote someone who is not mentioned' do
        expect { subject.call(account, text: 'test', quoted_status: quoted_status, visibility: 'direct') }.to raise_error(ActiveRecord::RecordInvalid, /#{I18n.t('statuses.errors.quoted_user_not_mentioned')}/)
        expect(account.statuses.count).to eq 0
      end

      it 'quotes someone who is mentioned' do
        status = subject.call(account, text: '@alice test', quoted_status: quoted_status, visibility: 'direct')

        expect(status.quote).to be_accepted
      end

      it 'quotes a remote account mentioned with its domain' do
        remote_account = Fabricate(:account, username: 'bob', domain: 'example.com', uri: 'https://example.com/users/bob')
        remote_status = Fabricate(:status, account: remote_account, uri: 'https://example.com/statuses/2')
        allow(ActivityPub::QuoteRequestWorker).to receive(:perform_async)

        status = subject.call(account, text: '@Bob@Example.com test', quoted_status: remote_status, visibility: 'direct')

        expect(status.quote).to be_pending
      end
    end

    context 'when scheduling a quote' do
      let(:quoted_status) { Fabricate(:status, quote_approval_policy: public_policy) }

      it 'stores the id of the quoted post' do
        scheduled_status = subject.call(account, text: 'test', quoted_status: quoted_status, scheduled_at: 2.hours.from_now)

        expect(scheduled_status).to be_a ScheduledStatus
        expect(scheduled_status.params['quoted_status_id']).to eq quoted_status.id
        expect(scheduled_status.params).to_not have_key('quoted_status')
      end
    end
  end

  it 'creates a status with limited visibility for silenced users' do
    status = subject.call(Fabricate(:account, silenced: true), text: 'test', visibility: :public)

    expect(status).to be_persisted
    expect(status.visibility).to eq "unlisted"
  end

  it 'creates a status for the given application' do
    application = Fabricate(:application)

    status = create_status_with_options(application: application)

    expect(status).to be_persisted
    expect(status.application).to eq application
  end

  it 'creates a status with a language set' do
    account = Fabricate(:account)
    text = 'This is an English text.'

    status = subject.call(account, text: text)

    expect(status.language).to eq 'en'
  end

  it 'processes mentions' do
    mention_service = double(:process_mentions_service)
    allow(mention_service).to receive(:call)
    allow(ProcessMentionsService).to receive(:new).and_return(mention_service)
    account = Fabricate(:account)

    status = subject.call(account, text: "test status update")

    expect(ProcessMentionsService).to have_received(:new)
    expect(mention_service).to have_received(:call).with(status)
  end

  it 'processes hashtags' do
    hashtags_service = double(:process_hashtags_service)
    allow(hashtags_service).to receive(:call)
    allow(ProcessHashtagsService).to receive(:new).and_return(hashtags_service)
    account = Fabricate(:account)

    status = subject.call(account, text: "test status update")

    expect(ProcessHashtagsService).to have_received(:new)
    expect(hashtags_service).to have_received(:call).with(status)
  end

  it 'gets distributed' do
    allow(DistributionWorker).to receive(:perform_async)
    allow(ActivityPub::DistributionWorker).to receive(:perform_async)

    account = Fabricate(:account)

    status = subject.call(account, text: "test status update")

    expect(DistributionWorker).to have_received(:perform_async).with(status.id)
    expect(ActivityPub::DistributionWorker).to have_received(:perform_async).with(status.id)
  end

  it 'crawls links' do
    allow(LinkCrawlWorker).to receive(:perform_async)
    account = Fabricate(:account)

    status = subject.call(account, text: "test status update")

    expect(LinkCrawlWorker).to have_received(:perform_async).with(status.id)
  end

  it 'attaches the given media to the created status' do
    account = Fabricate(:account)
    media = Fabricate(:media_attachment, account: account)

    status = subject.call(
      account,
      text: "test status update",
      media_ids: [media.id],
    )

    expect(media.reload.status).to eq status
  end

  it 'does not attach media from another account to the created status' do
    account = Fabricate(:account)
    media = Fabricate(:media_attachment, account: Fabricate(:account))

    status = subject.call(
      account,
      text: "test status update",
      media_ids: [media.id],
    )

    expect(media.reload.status).to eq nil
  end

  it 'does not allow attaching more than 4 files' do
    account = Fabricate(:account)

    expect do
      subject.call(
        account,
        text: "test status update",
        media_ids: [
          Fabricate(:media_attachment, account: account),
          Fabricate(:media_attachment, account: account),
          Fabricate(:media_attachment, account: account),
          Fabricate(:media_attachment, account: account),
          Fabricate(:media_attachment, account: account),
        ].map(&:id),
      )
    end.to raise_error(
      Mastodon::ValidationError,
      I18n.t('media_attachments.validations.too_many'),
    )
  end

  it 'does not allow attaching both videos and images' do
    account = Fabricate(:account)
    video   = Fabricate(:media_attachment, type: :video, account: account)
    image   = Fabricate(:media_attachment, type: :image, account: account)

    video.update(type: :video)

    expect do
      subject.call(
        account,
        text: "test status update",
        media_ids: [
          video,
          image,
        ].map(&:id),
      )
    end.to raise_error(
      Mastodon::ValidationError,
      I18n.t('media_attachments.validations.images_and_video'),
    )
  end

  it 'returns existing status when used twice with idempotency key' do
    account = Fabricate(:account)
    status1 = subject.call(account, text: 'test', idempotency: 'meepmeep')
    status2 = subject.call(account, text: 'test', idempotency: 'meepmeep')
    expect(status2.id).to eq status1.id
  end

  def create_status_with_options(**options)
    subject.call(Fabricate(:account), options.merge(text: 'test'))
  end
end
