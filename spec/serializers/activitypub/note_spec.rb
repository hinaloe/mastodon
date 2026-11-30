# frozen_string_literal: true

require 'rails_helper'

describe ActivityPub::NoteSerializer do
  let!(:account) { Fabricate(:account) }
  let!(:other)   { Fabricate(:account) }
  let!(:parent)  { Fabricate(:status, account: account, visibility: :public) }
  let!(:reply1)  { Fabricate(:status, account: account, thread: parent, visibility: :public) }
  let!(:reply2)  { Fabricate(:status, account: account, thread: parent, visibility: :public) }
  let!(:reply3)  { Fabricate(:status, account: other, thread: parent, visibility: :public) }
  let!(:reply4)  { Fabricate(:status, account: account, thread: parent, visibility: :public) }
  let!(:reply5)  { Fabricate(:status, account: account, thread: parent, visibility: :direct) }

  before(:each) do
    @serialization = ActiveModelSerializers::SerializableResource.new(parent, serializer: ActivityPub::NoteSerializer, adapter: ActivityPub::Adapter)
  end

  subject { JSON.parse(@serialization.to_json) }

  it 'has a Note type' do
    expect(subject['type']).to eql('Note')
  end

  it 'has likes and shares collections with their sizes' do
    expect(subject['likes']).to include('type' => 'Collection', 'totalItems' => 0)
    expect(subject['shares']).to include('type' => 'Collection', 'totalItems' => 0)
  end

  it 'has a replies collection' do
    expect(subject['replies']['type']).to eql('Collection')
  end

  it 'has a replies collection with a first Page' do
    expect(subject['replies']['first']['type']).to eql('CollectionPage')
  end

  it 'includes public self-replies in its replies collection' do
    expect(subject['replies']['first']['items']).to include(reply1.uri, reply2.uri, reply4.uri)
  end

  it 'does not include replies from others in its replies collection' do
    expect(subject['replies']['first']['items']).to_not include(reply3.uri)
  end

  it 'does not include replies with direct visibility in its replies collection' do
    expect(subject['replies']['first']['items']).to_not include(reply5.uri)
  end
end

describe ActivityPub::NoteSerializer, 'interactionPolicy' do
  subject { JSON.parse(ActiveModelSerializers::SerializableResource.new(status, serializer: ActivityPub::NoteSerializer, adapter: ActivityPub::Adapter).to_json) }

  let(:account) { Fabricate(:account) }

  context 'when anyone can quote the post' do
    let(:status) { Fabricate(:status, account: account, quote_approval_policy: InteractionPolicy::POLICY_FLAGS[:public] << 16) }

    it 'approves quotes from anyone automatically' do
      expect(subject['interactionPolicy']).to eq({ 'canQuote' => { 'automaticApproval' => ['https://www.w3.org/ns/activitystreams#Public'] } })
    end

    it 'defines the GoToSocial terms' do
      expect(subject['@context']).to include(a_hash_including('interactionPolicy' => anything, 'canQuote' => anything, 'automaticApproval' => anything))
    end
  end

  context 'when followers can quote the post' do
    let(:status) { Fabricate(:status, account: account, quote_approval_policy: InteractionPolicy::POLICY_FLAGS[:followers] << 16) }

    it 'approves quotes from followers automatically' do
      expect(subject['interactionPolicy']).to eq({ 'canQuote' => { 'automaticApproval' => [ActivityPub::TagManager.instance.followers_uri_for(account)] } })
    end
  end

  context 'when nobody can quote the post' do
    let(:status) { Fabricate(:status, account: account, quote_approval_policy: 0) }

    it 'only approves quotes from the author' do
      expect(subject['interactionPolicy']).to eq({ 'canQuote' => { 'automaticApproval' => [ActivityPub::TagManager.instance.uri_for(account)] } })
    end
  end

  context 'when the post is followers-only' do
    let(:status) { Fabricate(:status, account: account, visibility: :private, quote_approval_policy: InteractionPolicy::POLICY_FLAGS[:public] << 16) }

    it 'only approves quotes from the author' do
      expect(subject['interactionPolicy']).to eq({ 'canQuote' => { 'automaticApproval' => [ActivityPub::TagManager.instance.uri_for(account)] } })
    end
  end

  context 'when the post is remote' do
    let(:account) { Fabricate(:account, domain: 'example.com') }
    let(:status) { Fabricate(:status, account: account, uri: 'https://example.com/statuses/1', quote_approval_policy: InteractionPolicy::POLICY_FLAGS[:public] << 16) }

    it 'does not announce a policy' do
      expect(subject).to_not have_key('interactionPolicy')
    end
  end
end

describe ActivityPub::NoteSerializer, 'quotes' do
  subject { JSON.parse(ActiveModelSerializers::SerializableResource.new(status, serializer: ActivityPub::NoteSerializer, adapter: ActivityPub::Adapter).to_json) }

  let(:tag_manager) { ActivityPub::TagManager.instance }
  let(:account) { Fabricate(:account) }
  let(:status) { Fabricate(:status, account: account, text: 'Quoting') }
  let(:quoted_status) { Fabricate(:status, quote_approval_policy: InteractionPolicy::POLICY_FLAGS[:public] << 16) }

  context 'with an accepted quote' do
    let!(:quote) { Fabricate(:quote, status: status, quoted_status: quoted_status, state: :accepted) }

    it 'has the expected shape' do
      expect(subject).to include({
        'type' => 'Note',
        'quote' => tag_manager.uri_for(quoted_status),
        'quoteUri' => tag_manager.uri_for(quoted_status),
        '_misskey_quote' => tag_manager.uri_for(quoted_status),
        'quoteAuthorization' => tag_manager.approval_uri_for(quote),
      })
    end

    it 'defines the quote terms' do
      expect(subject['@context']).to include(a_hash_including('quote' => anything, 'quoteUri' => anything, '_misskey_quote' => anything, 'quoteAuthorization' => anything))
    end

    it 'links to the quoted post for software which does not support quotes' do
      expect(subject['content']).to include('<p class="quote-inline">RE: ')
    end
  end

  context 'with a pending quote' do
    before { Fabricate(:quote, status: status, quoted_status: quoted_status, state: :pending) }

    it 'does not announce an authorization' do
      expect(subject).to include('quote' => tag_manager.uri_for(quoted_status))
      expect(subject).to_not have_key('quoteAuthorization')
    end
  end

  context 'with a deleted quote' do
    before { Fabricate(:quote, status: status, quoted_status: nil, state: :accepted) }

    it 'has the expected shape' do
      expect(subject).to include({
        'type' => 'Note',
        'quote' => { 'type' => 'Tombstone' },
      })
      expect(subject).to_not have_key('_misskey_quote')
      expect(subject).to_not have_key('quoteUri')
    end
  end
end
