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
    expect(subject['webfinger']).to eq "acct:alice@#{Rails.configuration.x.local_domain}"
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
end
