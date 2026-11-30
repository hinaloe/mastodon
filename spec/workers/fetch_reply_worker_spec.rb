# frozen_string_literal: true

require 'rails_helper'

describe FetchReplyWorker do
  subject { described_class.new }

  let(:account) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/actor') }
  let(:uri) { 'https://example.com/statuses/1' }

  let(:note) do
    {
      '@context' => 'https://www.w3.org/ns/activitystreams',
      'id' => uri,
      'type' => 'Note',
      'content' => 'Lorem ipsum',
      'attributedTo' => account.uri,
      'to' => 'https://www.w3.org/ns/activitystreams#Public',
    }
  end

  it 'processes a prefetched body given as a hash, as Sidekiq passes it' do
    account
    subject.perform(uri, { 'prefetched_body' => note, 'request_id' => nil })

    expect(Status.find_by(uri: uri)).to_not be_nil
  end
end
