require 'rails_helper'

RSpec.describe ActivityPub::Activity::Create do
  let(:sender) { Fabricate(:account, followers_url: 'http://example.com/followers', domain: 'example.com', uri: 'https://example.com/actor') }

  let(:json) do
    {
      '@context': 'https://www.w3.org/ns/activitystreams',
      id: [ActivityPub::TagManager.instance.uri_for(sender), '#foo'].join,
      type: 'Create',
      actor: ActivityPub::TagManager.instance.uri_for(sender),
      object: object_json,
    }.with_indifferent_access
  end

  before do
    sender.update(uri: ActivityPub::TagManager.instance.uri_for(sender))

    stub_request(:get, 'http://example.com/attachment.png').to_return(request_fixture('avatar.txt'))
    stub_request(:get, 'http://example.com/emoji.png').to_return(body: attachment_fixture('emojo.png'))
    stub_request(:get, 'http://example.com/emojib.png').to_return(body: attachment_fixture('emojo.png'), headers: { 'Content-Type' => 'application/octet-stream' })
  end

  describe '#perform' do
    context 'when fetching' do
      subject { described_class.new(json, sender) }

      before do
        subject.perform
      end

      context 'with a quote policy' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            to: 'https://www.w3.org/ns/activitystreams#Public',
            interactionPolicy: {
              canQuote: {
                automaticApproval: ['http://example.com/followers', ActivityPub::TagManager.instance.uri_for(sender)],
                manualApproval: 'https://www.w3.org/ns/activitystreams#Public',
              },
            },
          }
        end

        it 'stores who can quote the post' do
          status = sender.statuses.first

          expect(status.quote_approval_policy).to eq((InteractionPolicy::POLICY_FLAGS[:followers] << 16) | InteractionPolicy::POLICY_FLAGS[:public])
        end
      end

      context 'without a quote policy' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            to: 'https://www.w3.org/ns/activitystreams#Public',
          }
        end

        it 'does not let anybody quote the post' do
          expect(sender.statuses.first.quote_approval_policy).to eq 0
        end
      end

      context 'when object publication date is below ISO8601 range' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            published: '-0977-11-03T08:31:22Z',
          }
        end

        it 'creates status with a valid creation date', :aggregate_failures do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.text).to eq 'Lorem ipsum'

          expect(status.created_at).to be_within(30).of(Time.now.utc)
        end
      end

      context 'when object publication date is above ISO8601 range' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            published: '10000-11-03T08:31:22Z',
          }
        end

        it 'creates status with a valid creation date', :aggregate_failures do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.text).to eq 'Lorem ipsum'

          expect(status.created_at).to be_within(30).of(Time.now.utc)
        end
      end

      context 'when object has been edited' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            published: '2022-01-22T15:00:00Z',
            updated: '2022-01-22T16:00:00Z',
          }
        end

        it 'creates status with appropriate creation and edition dates', :aggregate_failures do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.text).to eq 'Lorem ipsum'

          expect(status.created_at).to eq '2022-01-22T15:00:00Z'.to_datetime

          expect(status.edited?).to be true
          expect(status.edited_at).to eq '2022-01-22T16:00:00Z'.to_datetime
        end
      end

      context 'object has update date equal to creation date' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            published: '2022-01-22T15:00:00Z',
            updated: '2022-01-22T15:00:00Z',
          }
        end

        it 'creates status' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.text).to eq 'Lorem ipsum'
        end

        it 'does not mark status as edited' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.edited?).to eq false
        end
      end

      context 'unknown object type' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Banana',
            content: 'Lorem ipsum',
          }
        end

        it 'does not create a status' do
          expect(sender.statuses.count).to be_zero
        end
      end

      context 'standalone' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
          }
        end

        it 'creates status' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.text).to eq 'Lorem ipsum'
        end

        it 'missing to/cc defaults to direct privacy' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.visibility).to eq 'direct'
        end
      end

      context 'public with explicit public address' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            to: 'https://www.w3.org/ns/activitystreams#Public',
          }
        end

        it 'creates status' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.visibility).to eq 'public'
        end
      end

      context 'public with as:Public' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            to: 'as:Public',
          }
        end

        it 'creates status' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.visibility).to eq 'public'
        end
      end

      context 'public with Public' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            to: 'Public',
          }
        end

        it 'creates status' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.visibility).to eq 'public'
        end
      end

      context 'unlisted with explicit public address' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            cc: 'https://www.w3.org/ns/activitystreams#Public',
          }
        end

        it 'creates status' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.visibility).to eq 'unlisted'
        end
      end

      context 'unlisted with as:Public' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            cc: 'as:Public',
          }
        end

        it 'creates status' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.visibility).to eq 'unlisted'
        end
      end

      context 'unlisted with Public' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            cc: 'Public',
          }
        end

        it 'creates status' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.visibility).to eq 'unlisted'
        end
      end

      context 'private' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            to: 'http://example.com/followers',
          }
        end

        it 'creates status' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.visibility).to eq 'private'
        end
      end

      context 'private with inlined Collection in audience' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            to: {
              'type': 'OrderedCollection',
              'id': 'http://example.com/followers',
              'first': 'http://example.com/followers?page=true',
            }
          }
        end

        it 'creates status' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.visibility).to eq 'private'
        end
      end

      context 'limited' do
        let(:recipient) { Fabricate(:account) }

        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            to: ActivityPub::TagManager.instance.uri_for(recipient),
          }
        end

        it 'creates status' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.visibility).to eq 'limited'
        end

        it 'creates silent mention' do
          status = sender.statuses.first
          expect(status.mentions.first).to be_silent
        end
      end

      context 'direct' do
        let(:recipient) { Fabricate(:account) }

        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            to: ActivityPub::TagManager.instance.uri_for(recipient),
            tag: {
              type: 'Mention',
              href: ActivityPub::TagManager.instance.uri_for(recipient),
            },
          }
        end

        it 'creates status' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.visibility).to eq 'direct'
        end
      end

      context 'as a reply' do
        let(:original_status) { Fabricate(:status) }

        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            inReplyTo: ActivityPub::TagManager.instance.uri_for(original_status),
          }
        end

        it 'creates status' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.thread).to eq original_status
          expect(status.reply?).to be true
          expect(status.in_reply_to_account).to eq original_status.account
          expect(status.conversation).to eq original_status.conversation
        end
      end

      context 'with mentions' do
        let(:recipient) { Fabricate(:account) }

        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            tag: [
              {
                type: 'Mention',
                href: ActivityPub::TagManager.instance.uri_for(recipient),
              },
            ],
          }
        end

        it 'creates status' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.mentions.map(&:account)).to include(recipient)
        end
      end

      context 'with likes and shares counts' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            likes: { id: 'https://example.com/likes', type: 'Collection', totalItems: 50 },
            shares: { id: 'https://example.com/shares', type: 'Collection', totalItems: 100 },
          }
        end

        it 'stores the counts reported by the origin server' do
          status = sender.statuses.first

          expect(status.untrusted_favourites_count).to eq 50
          expect(status.untrusted_reblogs_count).to eq 100
        end
      end

      context 'with likes and shares given as URLs' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            likes: 'https://example.com/likes',
            shares: 'https://example.com/shares',
          }
        end

        it 'creates the status without counts' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.untrusted_favourites_count).to be_nil
        end
      end

      context 'with mentions missing href' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            tag: [
              {
                type: 'Mention',
              },
            ],
          }
        end

        it 'creates status' do
          status = sender.statuses.first
          expect(status).to_not be_nil
        end
      end

      context 'with media attachments' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            attachment: [
              {
                type: 'Document',
                mediaType: 'image/png',
                url: 'http://example.com/attachment.png',
              },
            ],
          }
        end

        it 'creates status' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.media_attachments.map(&:remote_url)).to include('http://example.com/attachment.png')
        end
      end


      context 'with media attachments with long description' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            attachment: [
              {
                type: 'Document',
                mediaType: 'image/png',
                url: 'http://example.com/attachment.png',
                name: '*' * 1500,
              },
            ],
          }
        end

        it 'creates status' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.media_attachments.map(&:description)).to include('*' * 1500)
        end
      end

      context 'with media attachments with long description as summary' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            attachment: [
              {
                type: 'Document',
                mediaType: 'image/png',
                url: 'http://example.com/attachment.png',
                summary: '*' * 1500,
              },
            ],
          }
        end

        it 'creates status' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.media_attachments.map(&:description)).to include('*' * 1500)
        end
      end

      context 'with media attachments with focal points' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            attachment: [
              {
                type: 'Document',
                mediaType: 'image/png',
                url: 'http://example.com/attachment.png',
                focalPoint: [0.5, -0.7],
              },
            ],
          }
        end

        it 'creates status' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.media_attachments.map(&:focus)).to include('0.5,-0.7')
        end
      end

      context 'with media attachments missing url' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            attachment: [
              {
                type: 'Document',
                mediaType: 'image/png',
              },
            ],
          }
        end

        it 'creates status' do
          status = sender.statuses.first
          expect(status).to_not be_nil
        end
      end

      context 'with hashtags' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            tag: [
              {
                type: 'Hashtag',
                href: 'http://example.com/blah',
                name: '#test',
              },
            ],
          }
        end

        it 'creates status' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.tags.map(&:name)).to include('test')
        end
      end

      context 'with hashtags missing name' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            tag: [
              {
                type: 'Hashtag',
                href: 'http://example.com/blah',
              },
            ],
          }
        end

        it 'creates status' do
          status = sender.statuses.first
          expect(status).to_not be_nil
        end
      end

      context 'with hashtags invalid name' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum',
            tag: [
              {
                type: 'Hashtag',
                href: 'http://example.com/blah',
                name: 'foo, #eh !',
              },
            ],
          }
        end

        it 'creates status' do
          status = sender.statuses.first
          expect(status).to_not be_nil
        end
      end

      context 'with emojis' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum :tinking:',
            tag: [
              {
                type: 'Emoji',
                icon: {
                  url: 'http://example.com/emoji.png',
                },
                name: 'tinking',
              },
            ],
          }
        end

        it 'creates status' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.emojis.map(&:shortcode)).to include('tinking')
        end
      end

      context 'with emojis served with invalid content-type' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum :tinkong:',
            tag: [
              {
                type: 'Emoji',
                icon: {
                  url: 'http://example.com/emojib.png',
                },
                name: 'tinkong',
              },
            ],
          }
        end

        it 'creates status' do
          status = sender.statuses.first

          expect(status).to_not be_nil
          expect(status.emojis.map(&:shortcode)).to include('tinkong')
        end
      end

      context 'with emojis missing name' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum :tinking:',
            tag: [
              {
                type: 'Emoji',
                icon: {
                  url: 'http://example.com/emoji.png',
                },
              },
            ],
          }
        end

        it 'creates status' do
          status = sender.statuses.first
          expect(status).to_not be_nil
        end
      end

      context 'with emojis missing icon' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            content: 'Lorem ipsum :tinking:',
            tag: [
              {
                type: 'Emoji',
                name: 'tinking',
              },
            ],
          }
        end

        it 'creates status' do
          status = sender.statuses.first
          expect(status).to_not be_nil
        end
      end

      context 'with poll' do
        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Question',
            content: 'Which color was the submarine?',
            oneOf: [
              {
                name: 'Yellow',
                replies: {
                  type: 'Collection',
                  totalItems: 10,
                },
              },
              {
                name: 'Blue',
                replies: {
                  type: 'Collection',
                  totalItems: 3,
                }
              },
            ],
          }
        end

        it 'creates status' do
          status = sender.statuses.first
          expect(status).to_not be_nil
          expect(status.poll).to_not be_nil
        end

        it 'creates a poll' do
          poll = sender.polls.first
          expect(poll).to_not be_nil
          expect(poll.status).to_not be_nil
          expect(poll.options).to eq %w(Yellow Blue)
          expect(poll.cached_tallies).to eq [10, 3]
        end
      end

      context 'when a vote to a local poll' do
        let(:poll) { Fabricate(:poll, options: %w(Yellow Blue)) }
        let!(:local_status) { Fabricate(:status, poll: poll) }

        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            name: 'Yellow',
            inReplyTo: ActivityPub::TagManager.instance.uri_for(local_status)
          }
        end

        it 'adds a vote to the poll with correct uri' do
          vote = poll.votes.first
          expect(vote).to_not be_nil
          expect(vote.uri).to eq object_json[:id]
          expect(poll.reload.cached_tallies).to eq [1, 0]
        end
      end

      context 'when a vote to an expired local poll' do
        let(:poll) do
          poll = Fabricate.build(:poll, options: %w(Yellow Blue), expires_at: 1.day.ago)
          poll.save(validate: false)
          poll
        end
        let!(:local_status) { Fabricate(:status, poll: poll) }

        let(:object_json) do
          {
            id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
            type: 'Note',
            name: 'Yellow',
            inReplyTo: ActivityPub::TagManager.instance.uri_for(local_status)
          }
        end

        it 'does not add a vote to the poll' do
          expect(poll.votes.first).to be_nil
        end
      end
    end

    context 'with an encrypted message' do
      let(:recipient) { Fabricate(:account) }
      let(:target_device) { Fabricate(:device, account: recipient) }

      subject { described_class.new(json, sender, delivery: true, delivered_to_account_id: recipient.id) }

      let(:object_json) do
        {
          id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
          type: 'EncryptedMessage',
          attributedTo: {
            type: 'Device',
            deviceId: '1234',
          },
          to: {
            type: 'Device',
            deviceId: target_device.device_id,
          },
          messageType: 1,
          cipherText: 'Foo',
          messageFranking: 'Baz678',
          digest: {
            digestAlgorithm: 'Bar456',
            digestValue: 'Foo123',
          },
        }
      end

      before do
        subject.perform
      end

      it 'creates an encrypted message' do
        encrypted_message = target_device.encrypted_messages.reload.first

        expect(encrypted_message).to_not be_nil
        expect(encrypted_message.from_device_id).to eq '1234'
        expect(encrypted_message.from_account).to eq sender
        expect(encrypted_message.type).to eq 1
        expect(encrypted_message.body).to eq 'Foo'
        expect(encrypted_message.digest).to eq 'Foo123'
      end

      it 'creates a message franking' do
        encrypted_message = target_device.encrypted_messages.reload.first
        message_franking  = encrypted_message.message_franking

        crypt = ActiveSupport::MessageEncryptor.new(SystemKey.current_key, serializer: Oj)
        json  = crypt.decrypt_and_verify(message_franking)

        expect(json['source_account_id']).to eq sender.id
        expect(json['target_account_id']).to eq recipient.id
        expect(json['original_franking']).to eq 'Baz678'
      end
    end

    context 'when sender is followed by local users' do
      subject { described_class.new(json, sender, delivery: true) }

      before do
        Fabricate(:account).follow!(sender)
        subject.perform
      end

      let(:object_json) do
        {
          id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
          type: 'Note',
          content: 'Lorem ipsum',
        }
      end

      it 'creates status' do
        status = sender.statuses.first

        expect(status).to_not be_nil
        expect(status.text).to eq 'Lorem ipsum'
      end
    end

    context 'when sender replies to local status' do
      let!(:local_status) { Fabricate(:status) }

      subject { described_class.new(json, sender, delivery: true) }

      before do
        subject.perform
      end

      let(:object_json) do
        {
          id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
          type: 'Note',
          content: 'Lorem ipsum',
          inReplyTo: ActivityPub::TagManager.instance.uri_for(local_status),
        }
      end

      it 'creates status' do
        status = sender.statuses.first

        expect(status).to_not be_nil
        expect(status.text).to eq 'Lorem ipsum'
      end
    end

    context 'when sender targets a local user' do
      let!(:local_account) { Fabricate(:account) }

      subject { described_class.new(json, sender, delivery: true) }

      before do
        subject.perform
      end

      let(:object_json) do
        {
          id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
          type: 'Note',
          content: 'Lorem ipsum',
          to: ActivityPub::TagManager.instance.uri_for(local_account),
        }
      end

      it 'creates status' do
        status = sender.statuses.first

        expect(status).to_not be_nil
        expect(status.text).to eq 'Lorem ipsum'
      end
    end

    context 'when sender cc\'s a local user' do
      let!(:local_account) { Fabricate(:account) }

      subject { described_class.new(json, sender, delivery: true) }

      before do
        subject.perform
      end

      let(:object_json) do
        {
          id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
          type: 'Note',
          content: 'Lorem ipsum',
          cc: ActivityPub::TagManager.instance.uri_for(local_account),
        }
      end

      it 'creates status' do
        status = sender.statuses.first

        expect(status).to_not be_nil
        expect(status.text).to eq 'Lorem ipsum'
      end
    end

    context 'with a mention of an account on an unreachable server' do
      subject { described_class.new(json, sender) }

      let(:unreachable_uri) { 'https://unreachable.example/actor' }

      around do |example|
        Sidekiq::Testing.fake! do
          example.run
          Sidekiq::Worker.clear_all
        end
      end

      let(:object_json) do
        {
          id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
          type: 'Note',
          content: 'Lorem ipsum',
          tag: [
            {
              type: 'Mention',
              href: unreachable_uri,
            },
          ],
        }
      end

      before do
        stub_request(:get, unreachable_uri).to_raise(HTTP::ConnectionError)
        subject.perform
      end

      it 'creates the status anyway' do
        expect(sender.statuses.first).to_not be_nil
      end

      it 'queues the mention to be resolved later' do
        expect(MentionResolveWorker).to have_enqueued_sidekiq_job(sender.statuses.first.id, unreachable_uri, anything)
      end
    end

    context 'when the sender has no relevance to local activity' do
      subject { described_class.new(json, sender, delivery: true) }

      before do
        subject.perform
      end

      let(:object_json) do
        {
          id: [ActivityPub::TagManager.instance.uri_for(sender), '#bar'].join,
          type: 'Note',
          content: 'Lorem ipsum',
        }
      end

      it 'does not create anything' do
        expect(sender.statuses.count).to eq 0
      end
    end
  end

  describe 'quote posts' do
    subject { described_class.new(json, sender) }

    let(:quoted_account) { Fabricate(:account, domain: 'quoted.example.com', uri: 'https://quoted.example.com/users/bob') }
    let(:quoted_status) { Fabricate(:status, account: quoted_account, uri: 'https://quoted.example.com/statuses/1') }
    let(:approval_uri) { 'https://quoted.example.com/quote-approval' }
    let(:object_uri) { [ActivityPub::TagManager.instance.uri_for(sender), '#quote'].join }

    let(:json) do
      {
        '@context': [
          'https://www.w3.org/ns/activitystreams',
          {
            quote: { '@id': 'https://w3id.org/fep/044f#quote', '@type': '@id' },
            quoteAuthorization: { '@id': 'https://w3id.org/fep/044f#quoteAuthorization', '@type': '@id' },
          },
        ],
        id: [ActivityPub::TagManager.instance.uri_for(sender), '#foo'].join,
        type: 'Create',
        actor: ActivityPub::TagManager.instance.uri_for(sender),
        object: object_json,
      }.deep_stringify_keys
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
        attributedTo: ActivityPub::TagManager.instance.uri_for(quoted_account),
        interactingObject: object_uri,
        interactionTarget: ActivityPub::TagManager.instance.uri_for(quoted_status),
      }
    end

    def note(**attributes)
      {
        id: object_uri,
        type: 'Note',
        to: 'https://www.w3.org/ns/activitystreams#Public',
        content: '<p>woah what she said is amazing</p>',
      }.merge(attributes)
    end

    context 'with an unverifiable quote of a known post' do
      let(:object_json) { note(quote: quoted_status.uri) }

      it 'creates a status with an unverified quote' do
        expect { subject.perform }.to change(sender.statuses, :count).by(1)

        expect(sender.statuses.first.quote).to have_attributes(
          quoted_status: quoted_status,
          state: 'pending',
          legacy: false,
          approval_uri: nil
        )
      end
    end

    context 'with an unverifiable quote of a known post, with a summary but no text' do
      let(:object_json) { note(content: '', summary: 'beware', quote: quoted_status.uri) }

      it 'creates a status with an unverified quote' do
        expect { subject.perform }.to change(sender.statuses, :count).by(1)

        expect(sender.statuses.first.quote).to have_attributes(quoted_status: quoted_status, state: 'pending')
      end
    end

    context 'with a quote of a deleted post' do
      let(:object_json) { note(quote: { type: 'Tombstone' }) }

      it 'creates a status with a deleted quote' do
        expect { subject.perform }.to change(sender.statuses, :count).by(1)

        expect(sender.statuses.first.quote).to have_attributes(quoted_status: nil, state: 'deleted')
      end
    end

    context 'with a Misskey-style quote' do
      let(:object_json) { note(_misskey_quote: quoted_status.uri, quoteUrl: quoted_status.uri) }

      it 'creates a status with a legacy unverified quote' do
        subject.perform

        expect(sender.statuses.first.quote).to have_attributes(quoted_status: quoted_status, state: 'pending', legacy: true)
      end
    end

    context 'with a quote of an unavailable post' do
      let(:unknown_post_uri) { 'https://unavailable.example.com/unavailable-post' }
      let(:object_json) { note(quote: unknown_post_uri) }

      before do
        stub_request(:get, unknown_post_uri).to_return(status: 404)
      end

      it 'creates a status with an unverified quote' do
        expect { subject.perform }.to change(sender.statuses, :count).by(1)

        expect(sender.statuses.first.quote).to have_attributes(quoted_status: nil, state: 'pending', approval_uri: nil)
      end
    end

    context 'with a verifiable quote of a known post' do
      let(:object_json) { note(quote: quoted_status.uri, quoteAuthorization: approval_uri) }

      before do
        stub_request(:get, approval_uri).to_return(headers: { 'Content-Type': 'application/activity+json' }, body: quote_authorization_json.to_json)
      end

      it 'creates a status with a verified quote' do
        expect { subject.perform }.to change(sender.statuses, :count).by(1)

        expect(sender.statuses.first.quote).to have_attributes(quoted_status: quoted_status, state: 'accepted', approval_uri: approval_uri)
      end
    end

    context 'with a quote claiming the authorization given to another post (GHSA-q4g8-82c5-9h33)' do
      let(:legitimate_status) { Fabricate(:status, account: Fabricate(:account, domain: 'legit.example.com'), uri: 'https://legit.example.com/statuses/1') }
      let!(:legitimate_quote) { Fabricate(:quote, status: legitimate_status, quoted_status: quoted_status, approval_uri: approval_uri, state: :accepted) }
      let(:object_json) { note(quote: quoted_status.uri, quoteAuthorization: approval_uri) }

      before do
        stub_request(:get, approval_uri).to_return(headers: { 'Content-Type': 'application/activity+json' }, body: quote_authorization_json.merge(interactingObject: legitimate_status.uri).to_json)
      end

      it 'does not store the authorization on the claiming quote' do
        expect { subject.perform }.to change(sender.statuses, :count).by(1)

        expect(sender.statuses.first.quote).to have_attributes(quoted_status: quoted_status, state: 'pending', approval_uri: nil)
        expect(legitimate_quote.reload).to have_attributes(state: 'accepted', approval_uri: approval_uri)
      end

      it 'lets the quoted account revoke the quote which was given the authorization' do
        subject.perform

        delete_json = {
          '@context': 'https://www.w3.org/ns/activitystreams',
          id: 'https://quoted.example.com/deletes/1',
          type: 'Delete',
          actor: quoted_account.uri,
          object: approval_uri,
        }.deep_stringify_keys
        ActivityPub::Activity::Delete.new(delete_json, quoted_account).perform

        expect(legitimate_quote.reload).to have_attributes(state: 'revoked', approval_uri: nil)
        expect(sender.statuses.first.quote).to have_attributes(state: 'pending', approval_uri: nil)
      end
    end

    context 'with a quote of a known reblog that is otherwise valid' do
      let(:quoted_status) { Fabricate(:status, account: quoted_account, reblog: Fabricate(:status), uri: 'https://quoted.example.com/statuses/1') }
      let(:object_json) { note(quote: quoted_status.uri, quoteAuthorization: approval_uri) }

      before do
        stub_request(:get, approval_uri).to_return(headers: { 'Content-Type': 'application/activity+json' }, body: quote_authorization_json.to_json)
      end

      it 'creates a status without the verified quote' do
        expect { subject.perform }.to change(sender.statuses, :count).by(1)

        quote = sender.statuses.first.quote
        expect(quote.state).to_not eq 'accepted'
        expect(quote.quoted_status).to be_nil
      end
    end

    context 'with a quote authorization on the local server' do
      let(:object_json) { note(quote: quoted_status.uri, quoteAuthorization: 'https://cb6e6126.ngrok.io/approvals/1') }

      it 'ignores the authorization' do
        subject.perform

        expect(sender.statuses.first.quote).to have_attributes(state: 'pending', approval_uri: nil)
        expect(a_request(:get, 'https://cb6e6126.ngrok.io/approvals/1')).to_not have_been_made
      end
    end

    context 'with a quote of a post whose server cannot be reached' do
      let(:unknown_post_uri) { 'https://quoted.example.com/statuses/unknown' }
      let(:object_json) { note(quote: unknown_post_uri, quoteAuthorization: approval_uri) }

      around do |example|
        Sidekiq::Testing.fake! do
          example.run
          Sidekiq::Worker.clear_all
        end
      end

      before do
        stub_request(:get, approval_uri).to_return(headers: { 'Content-Type': 'application/activity+json' }, body: quote_authorization_json.merge(interactionTarget: unknown_post_uri).to_json)
        stub_request(:get, unknown_post_uri).to_raise(HTTP::ConnectionError)
      end

      it 'creates the status and schedules the verification for later' do
        expect { subject.perform }.to change(sender.statuses, :count).by(1)

        quote = sender.statuses.first.quote
        expect(quote).to have_attributes(state: 'pending', approval_uri: nil)
        expect(ActivityPub::RefetchAndVerifyQuoteWorker).to have_enqueued_sidekiq_job(quote.id, unknown_post_uri, { 'request_id' => nil, 'approval_uri' => approval_uri })
      end
    end

    context 'with a quote without authorization of a post whose server cannot be reached' do
      let(:unknown_post_uri) { 'https://quoted.example.com/statuses/unknown' }
      let(:object_json) { note(_misskey_quote: unknown_post_uri) }

      around do |example|
        Sidekiq::Testing.fake! do
          example.run
          Sidekiq::Worker.clear_all
        end
      end

      before do
        stub_request(:get, unknown_post_uri).to_return(status: 503)
      end

      it 'creates and distributes the status and schedules the fetch for later' do
        expect { subject.perform }.to change(sender.statuses, :count).by(1)

        status = sender.statuses.first
        expect(status.quote).to have_attributes(quoted_status: nil, state: 'pending', legacy: true)
        expect(DistributionWorker).to have_enqueued_sidekiq_job(status.id, anything)
        expect(ActivityPub::RefetchAndVerifyQuoteWorker).to have_enqueued_sidekiq_job(status.quote.id, unknown_post_uri, { 'request_id' => nil, 'approval_uri' => nil })
      end
    end

    context 'with quotes that cannot be fetched at all' do
      around do |example|
        Sidekiq::Testing.fake! do
          example.run
          Sidekiq::Worker.clear_all
        end
      end

      context 'with a quote URI of an unsupported scheme' do
        let(:object_json) { note(quote: 'ftp://example.com/x') }

        it 'creates and distributes the status with a pending quote' do
          expect { subject.perform }.to change(sender.statuses, :count).by(1)

          status = sender.statuses.first
          expect(status.quote).to have_attributes(quoted_status: nil, state: 'pending')
          expect(DistributionWorker).to have_enqueued_sidekiq_job(status.id, anything)
        end
      end

      context 'with a quote URI which is not a URL' do
        let(:object_json) { note(quote: 'not a url') }

        it 'creates and distributes the status with a pending quote' do
          expect { subject.perform }.to change(sender.statuses, :count).by(1)

          status = sender.statuses.first
          expect(status.quote).to have_attributes(quoted_status: nil, state: 'pending')
          expect(DistributionWorker).to have_enqueued_sidekiq_job(status.id, anything)
        end
      end

      context 'with an approval on a forbidden host' do
        let(:object_json) { note(quote: quoted_status.uri, quoteAuthorization: approval_uri) }

        before do
          stub_request(:get, approval_uri).to_raise(Mastodon::HostValidationError)
        end

        it 'creates and distributes the status with a pending quote' do
          expect { subject.perform }.to change(sender.statuses, :count).by(1)

          status = sender.statuses.first
          expect(status.quote).to have_attributes(quoted_status: quoted_status, state: 'pending')
          expect(DistributionWorker).to have_enqueued_sidekiq_job(status.id, anything)
          expect(ActivityPub::RefetchAndVerifyQuoteWorker.jobs).to be_empty
        end
      end

      context 'with an approval on a server that times out' do
        let(:object_json) { note(quote: quoted_status.uri, quoteAuthorization: approval_uri) }

        before do
          stub_request(:get, approval_uri).to_raise(HTTP::TimeoutError)
        end

        it 'creates and distributes the status and schedules the verification for later' do
          expect { subject.perform }.to change(sender.statuses, :count).by(1)

          status = sender.statuses.first
          expect(DistributionWorker).to have_enqueued_sidekiq_job(status.id, anything)
          expect(ActivityPub::RefetchAndVerifyQuoteWorker).to have_enqueued_sidekiq_job(status.quote.id, quoted_status.uri, { 'request_id' => nil, 'approval_uri' => approval_uri })
        end
      end
    end

    context 'when the verification fails unexpectedly' do
      let(:object_json) { note(quote: quoted_status.uri, quoteAuthorization: approval_uri) }

      around do |example|
        Sidekiq::Testing.fake! do
          example.run
          Sidekiq::Worker.clear_all
        end
      end

      context 'with a race condition' do
        before do
          allow(ActivityPub::VerifyQuoteService).to receive(:new).and_return(instance_double(ActivityPub::VerifyQuoteService))
          allow(ActivityPub::VerifyQuoteService.new).to receive(:call).and_raise(Mastodon::RaceConditionError)
        end

        it 'distributes the status and schedules the verification for later' do
          expect { subject.perform }.to change(sender.statuses, :count).by(1)

          status = sender.statuses.first
          expect(DistributionWorker).to have_enqueued_sidekiq_job(status.id, anything)
          expect(ActivityPub::RefetchAndVerifyQuoteWorker).to have_enqueued_sidekiq_job(status.quote.id, quoted_status.uri, { 'request_id' => nil, 'approval_uri' => approval_uri })
        end
      end

      context 'with an invalid record' do
        before do
          allow(ActivityPub::VerifyQuoteService).to receive(:new).and_return(instance_double(ActivityPub::VerifyQuoteService))
          allow(ActivityPub::VerifyQuoteService.new).to receive(:call).and_raise(ActiveRecord::RecordInvalid)
        end

        it 'distributes the status without scheduling the verification' do
          expect { subject.perform }.to change(sender.statuses, :count).by(1)

          status = sender.statuses.first
          expect(status.quote).to have_attributes(state: 'pending')
          expect(DistributionWorker).to have_enqueued_sidekiq_job(status.id, anything)
          expect(ActivityPub::RefetchAndVerifyQuoteWorker.jobs).to be_empty
        end
      end
    end

    context 'with a chain of quotes deeper than the synchronous limit' do
      let(:object_json) { note(quote: 'https://quoted.example.com/statuses/chain-0') }

      around do |example|
        Sidekiq::Testing.fake! do
          example.run
          Sidekiq::Worker.clear_all
        end
      end

      before do
        stub_request(:get, quoted_account.uri).to_return(status: 404)

        5.times do |i|
          stub_request(:get, "https://quoted.example.com/statuses/chain-#{i}").to_return(
            headers: { 'Content-Type': 'application/activity+json' },
            body: {
              '@context': ['https://www.w3.org/ns/activitystreams', { quote: { '@id': 'https://w3id.org/fep/044f#quote', '@type': '@id' } }],
              id: "https://quoted.example.com/statuses/chain-#{i}",
              type: 'Note',
              to: 'https://www.w3.org/ns/activitystreams#Public',
              attributedTo: quoted_account.uri,
              content: "chain #{i}",
              quote: "https://quoted.example.com/statuses/chain-#{i + 1}",
            }.to_json
          )
        end
      end

      it 'stops fetching quoted posts synchronously and schedules the rest for later' do
        subject.perform

        expect(a_request(:get, 'https://quoted.example.com/statuses/chain-2')).to have_been_made.once
        expect(a_request(:get, 'https://quoted.example.com/statuses/chain-3')).to_not have_been_made

        quote = Status.find_by(uri: 'https://quoted.example.com/statuses/chain-2').quote
        expect(quote).to have_attributes(quoted_status: nil, state: 'pending')
        expect(ActivityPub::RefetchAndVerifyQuoteWorker).to have_enqueued_sidekiq_job(quote.id, 'https://quoted.example.com/statuses/chain-3', hash_including('approval_uri' => nil))
      end
    end
  end
end
