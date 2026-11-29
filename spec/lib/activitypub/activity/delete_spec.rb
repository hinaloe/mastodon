require 'rails_helper'

RSpec.describe ActivityPub::Activity::Delete do
  let(:sender) { Fabricate(:account, domain: 'example.com') }
  let(:status) { Fabricate(:status, account: sender, uri: 'foobar') }

  let(:json) do
    {
      '@context': 'https://www.w3.org/ns/activitystreams',
      id: 'foo',
      type: 'Delete',
      actor: ActivityPub::TagManager.instance.uri_for(sender),
      object: ActivityPub::TagManager.instance.uri_for(status),
      signature: 'foo',
    }.with_indifferent_access
  end

  describe '#perform' do
    subject { described_class.new(json, sender) }

    before do
      subject.perform
    end

    it 'deletes sender\'s status' do
      expect(Status.find_by(id: status.id)).to be_nil
    end
  end

  context 'when the status has been reblogged' do
    describe '#perform' do
      subject { described_class.new(json, sender) }
      let!(:reblogger) { Fabricate(:account) }
      let!(:follower)  { Fabricate(:account, username: 'follower', protocol: :activitypub, domain: 'example.com', inbox_url: 'http://example.com/inbox') }
      let!(:reblog)    { Fabricate(:status, account: reblogger, reblog: status) }

      before do
        stub_request(:post, 'http://example.com/inbox').to_return(status: 200)
        follower.follow!(reblogger)
        subject.perform
      end

      it 'deletes sender\'s status' do
        expect(Status.find_by(id: status.id)).to be_nil
      end

      it 'sends delete activity to followers of rebloggers' do
        expect(a_request(:post, 'http://example.com/inbox')).to have_been_made.once
      end
    end
  end

  context 'when the status has been reported' do
    describe '#perform' do
      subject { described_class.new(json, sender) }
      let!(:reporter) { Fabricate(:account) }

      before do
        reporter.reports.create!(target_account: status.account, status_ids: [status.id], forwarded: false)
        subject.perform
      end

      it 'marks the status as deleted' do
        expect(Status.find_by(id: status.id)).to be_nil
      end

      it 'actually keeps a copy for inspection' do
        expect(Status.with_discarded.find_by(id: status.id)).to_not be_nil
      end
    end
  end

  context 'when the deleted object is a feature authorization' do
    subject { described_class.new(json, sender) }

    let(:sender) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/users/bob') }
    let(:approval_uri) { 'https://example.com/feature_authorizations/1' }
    let!(:collection_item) do
      Fabricate(:collection_item, account: sender, collection: Fabricate(:remote_collection, uri: 'https://other.example.com/collections/1'), uri: 'https://other.example.com/featured_items/1', object_uri: sender.uri, approval_uri:, approval_last_verified_at: 1.hour.ago)
    end

    let(:json) do
      {
        '@context': 'https://www.w3.org/ns/activitystreams',
        id: 'foo',
        type: 'Delete',
        actor: ActivityPub::TagManager.instance.uri_for(sender),
        object: object_json,
        signature: 'foo',
      }.deep_stringify_keys
    end

    context 'when referenced by URI' do
      let(:object_json) { approval_uri }

      it 'stops featuring the account' do
        expect { subject.perform }
          .to change { collection_item.reload.state }.from('accepted').to('rejected')

        expect(collection_item.collection.items_for).to be_empty
      end
    end

    context 'when inlined' do
      let(:object_json) do
        {
          type: 'FeatureAuthorization',
          id: approval_uri,
          interactingObject: collection_item.collection.uri,
          interactionTarget: sender.uri,
        }
      end

      it 'stops featuring the account' do
        expect { subject.perform }
          .to change { collection_item.reload.state }.from('accepted').to('rejected')
      end
    end

    context 'when sent by someone else than the featured account' do
      subject { described_class.new(json, other) }

      let(:other) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/users/mallory') }
      let(:object_json) { approval_uri }

      it 'does not change the item' do
        expect { subject.perform }
          .to_not(change { collection_item.reload.state })
      end
    end

    context 'when sent by the author of the collection' do
      subject { described_class.new(json, collection_item.collection.account) }

      let(:object_json) { approval_uri }

      it 'does not change the item' do
        expect { subject.perform }
          .to_not(change { collection_item.reload.state })
      end
    end
  end

  context 'when the deleted object is a quote authorization' do
    subject { described_class.new(json, sender) }

    let(:sender) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/users/bob') }
    let(:quoter) { Fabricate(:account, domain: 'b.example.com') }
    let(:quoting_status) { Fabricate(:status, account: quoter) }
    let(:quoted_status) { Fabricate(:status, account: sender, uri: 'https://example.com/statuses/1234') }
    let!(:quote) { Fabricate(:quote, approval_uri: 'https://example.com/approvals/1234', state: :accepted, status: quoting_status, quoted_status: quoted_status) }

    let(:json) do
      {
        '@context': 'https://www.w3.org/ns/activitystreams',
        id: 'foo',
        type: 'Delete',
        actor: ActivityPub::TagManager.instance.uri_for(sender),
        object: object_json,
        signature: 'foo',
      }.deep_stringify_keys
    end

    context 'when referenced by URI' do
      let(:object_json) { quote.approval_uri }

      it 'revokes the quote' do
        expect { subject.perform }
          .to change { quote.reload.state }.to('revoked')

        expect(quote.reload.approval_uri).to be_nil
        expect(quoting_status.reload).to_not be_nil
      end

      it 'distributes the quoting post without notifying of an edit' do
        Sidekiq::Testing.fake! do
          subject.perform

          expect(DistributionWorker).to have_enqueued_sidekiq_job(quoting_status.id, { 'update' => true, 'skip_notifications' => true })
        ensure
          Sidekiq::Worker.clear_all
        end
      end
    end

    context 'when inlined' do
      let(:object_json) do
        {
          type: 'QuoteAuthorization',
          id: quote.approval_uri,
          attributedTo: ActivityPub::TagManager.instance.uri_for(sender),
          interactingObject: ActivityPub::TagManager.instance.uri_for(quoting_status),
          interactionTarget: ActivityPub::TagManager.instance.uri_for(quoted_status),
        }
      end

      it 'revokes the quote' do
        expect { subject.perform }
          .to change { quote.reload.state }.to('revoked')
      end
    end

    context 'when sent by someone else than the quoted account' do
      subject { described_class.new(json, other) }

      let(:other) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/users/mallory') }
      let(:object_json) { quote.approval_uri }

      it 'does not revoke the quote' do
        expect { subject.perform }
          .to_not(change { quote.reload.state })
      end
    end

    context 'when the quoting post has been soft-deleted' do
      let(:object_json) { quote.approval_uri }

      around do |example|
        Sidekiq::Testing.fake! do
          example.run
          Sidekiq::Worker.clear_all
        end
      end

      before do
        quoting_status.discard
      end

      it 'revokes the quote without distributing or forwarding the post' do
        expect { subject.perform }
          .to change { quote.reload.state }.to('revoked')

        expect(quote.approval_uri).to be_nil
        expect(DistributionWorker.jobs).to be_empty
        expect(ActivityPub::LowPriorityDeliveryWorker.jobs).to be_empty
      end
    end

    context 'when another post claimed the same authorization' do
      let(:object_json) { quote.approval_uri }
      let(:claiming_status) { Fabricate(:status, account: Fabricate(:account, domain: 'mallory.example.com')) }
      let!(:claiming_quote) { Fabricate(:quote, approval_uri: nil, state: :pending, status: claiming_status, quoted_status: quoted_status) }

      it 'revokes the quote which was given the authorization' do
        expect { subject.perform }
          .to change { quote.reload.state }.to('revoked')
          .and(not_change { claiming_quote.reload.state })
      end
    end

    context 'when the quoting post is local' do
      let(:quoter) { Fabricate(:account) }
      let(:quoting_status) { Fabricate(:status, account: quoter, text: 'Quoting') }
      let(:object_json) { quote.approval_uri }

      it 'revokes the quote and updates local timelines without notifying of an edit' do
        Sidekiq::Testing.fake! do
          expect { subject.perform }
            .to change { quote.reload.state }.to('revoked')

          expect(quote.approval_uri).to be_nil
          expect(DistributionWorker).to have_enqueued_sidekiq_job(quoting_status.id, { 'update' => true, 'skip_notifications' => true })
        ensure
          Sidekiq::Worker.clear_all
        end
      end
    end

    context 'when the quote was never accepted' do
      let!(:quote) { Fabricate(:quote, approval_uri: nil, state: :pending, status: quoting_status, quoted_status: quoted_status) }
      let(:object_json) { 'https://example.com/approvals/1234' }

      it 'does not change the quote' do
        expect { subject.perform }
          .to_not(change { quote.reload.state })
      end
    end
  end
end
