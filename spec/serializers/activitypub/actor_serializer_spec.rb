# frozen_string_literal: true

require 'rails_helper'

describe ActivityPub::ActorSerializer do
  subject { JSON.parse(ActiveModelSerializers::SerializableResource.new(account, serializer: described_class, adapter: ActivityPub::Adapter).to_json) }

  let(:account) do
    Fabricate(:account,
              username: 'alice',
              indexable: true,
              memorial: true,
              avatar: attachment_fixture('avatar.gif'),
              avatar_description: 'A cat',
              header: attachment_fixture('attachment.jpg'),
              header_description: 'A field')
  end

  it 'includes search indexing consent and memorial state' do
    expect(subject).to include('indexable' => true, 'memorial' => true)
  end

  it 'includes the WebFinger address' do
    expect(subject['webfinger']).to eq "alice@#{Rails.configuration.x.local_domain}"
  end

  it 'includes the image descriptions' do
    expect(subject['icon']).to include('type' => 'Image', 'summary' => 'A cat')
    expect(subject['image']).to include('type' => 'Image', 'summary' => 'A field')
  end

  it 'defines the new terms in its context' do
    extensions = subject['@context'].find { |item| item.is_a?(Hash) }
    expect(extensions.keys).to include('indexable', 'memorial', 'webfinger')
  end

  context 'when the account is suspended' do
    before { account.suspend! }

    it 'is not indexable' do
      expect(subject['indexable']).to be false
    end
  end

  describe 'interaction policy' do
    let(:account) { Fabricate(:account, discoverable: true) }

    it 'defines the terms in its context' do
      extensions = subject['@context'].find { |item| item.is_a?(Hash) }
      expect(extensions.keys).to include('interactionPolicy', 'canFeature', 'automaticApproval')
    end

    context 'when actor is discoverable' do
      it 'includes an automatic policy allowing everyone' do
        expect(subject).to include('interactionPolicy' => {
          'canFeature' => {
            'automaticApproval' => ['https://www.w3.org/ns/activitystreams#Public'],
          },
        })
      end

      context 'when actor is locked' do
        let(:account) { Fabricate(:account, discoverable: true, locked: true) }

        it 'includes an automatic policy allowing followers' do
          expect(subject).to include('interactionPolicy' => {
            'canFeature' => {
              'automaticApproval' => [subject['followers']],
            },
          })
          expect(subject['followers']).to eq ActivityPub::TagManager.instance.followers_uri_for(account)
        end
      end
    end

    context 'when actor is not discoverable' do
      let(:account) { Fabricate(:account, discoverable: false) }

      it 'includes an automatic policy limited to the actor itself' do
        expect(subject).to include('interactionPolicy' => {
          'canFeature' => {
            'automaticApproval' => [ActivityPub::TagManager.instance.uri_for(account)],
          },
        })
      end
    end

    context 'when the actor chose who can feature them' do
      let(:account) { Fabricate(:account, discoverable: false, feature_approval_policy: Account.feature_approval_policy_for('followers')) }

      it 'includes the chosen policy' do
        expect(subject).to include('interactionPolicy' => {
          'canFeature' => {
            'automaticApproval' => [ActivityPub::TagManager.instance.followers_uri_for(account)],
          },
        })
      end
    end

    it 'does not point to featured collections, which local accounts do not have' do
      expect(subject).to_not have_key('featuredCollections')
    end
  end
end
