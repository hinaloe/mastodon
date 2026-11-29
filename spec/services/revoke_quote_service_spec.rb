# frozen_string_literal: true

require 'rails_helper'

RSpec.describe RevokeQuoteService do
  subject { described_class.new }

  let!(:alice) { Fabricate(:account) }
  let!(:hank) { Fabricate(:account, username: 'hank', protocol: :activitypub, domain: 'example.com', inbox_url: 'http://example.com/inbox') }
  let!(:quoter) { Fabricate(:account, username: 'quoter', protocol: :activitypub, domain: 'quoter.example', inbox_url: 'http://quoter.example/users/quoter/inbox', shared_inbox_url: 'http://quoter.example/inbox') }

  let(:status) { Fabricate(:status, account: alice) }
  let(:quoting_visibility) { :public }
  let(:quoting_status) { Fabricate(:status, account: quoter, visibility: quoting_visibility, uri: 'http://quoter.example/statuses/1') }
  let(:quote) { Fabricate(:quote, status: quoting_status, quoted_status: status, state: :accepted) }

  let(:expected_delete) do
    satisfying do |body|
      json = JSON.parse(body)
      json['type'] == 'Delete' &&
        json['actor'] == ActivityPub::TagManager.instance.uri_for(alice) &&
        json['signature'].present? &&
        json['object']['type'] == 'QuoteAuthorization' &&
        json['object']['id'] == ActivityPub::TagManager.instance.approval_uri_for(quote, check_approval: false) &&
        json['object']['attributedTo'] == ActivityPub::TagManager.instance.uri_for(alice) &&
        json['object']['interactionTarget'] == ActivityPub::TagManager.instance.uri_for(status) &&
        json['object']['interactingObject'] == quoting_status.uri
    end
  end

  before do
    hank.follow!(alice)
    %w(example.com quoter.example).each { |domain| stub_request(:post, "http://#{domain}/inbox").to_return(status: 200) }
  end

  context 'with an accepted quote' do
    it 'revokes the quote' do
      expect { subject.call(quote) }
        .to change { quote.reload.state }.from('accepted').to('revoked')
    end

    it 'sends a signed Delete of the authorization to the server of the quoting post and the followers of the quoted author' do
      subject.call(quote)

      expect(a_request(:post, 'http://quoter.example/inbox').with(body: expected_delete)).to have_been_made.once
      expect(a_request(:post, 'http://example.com/inbox').with(body: expected_delete)).to have_been_made.once
    end

    context 'when the quoting post is followers-only' do
      let(:quoting_visibility) { :private }

      it 'tells the server of the quoting post, at its shared inbox' do
        subject.call(quote)

        expect(a_request(:post, 'http://quoter.example/inbox').with(body: expected_delete)).to have_been_made.once
        expect(a_request(:post, 'http://quoter.example/users/quoter/inbox')).to_not have_been_made
      end

      it 'does not tell the followers of the quoted author about it' do
        subject.call(quote)

        expect(a_request(:post, 'http://example.com/inbox')).to_not have_been_made
      end
    end
  end

  context 'when the quoting post has been soft-deleted' do
    before { quoting_status.discard }

    it 'revokes the quote without sending anything' do
      expect { subject.call(Quote.find(quote.id)) }.to_not raise_error

      expect(quote.reload).to be_revoked
      expect(a_request(:post, %r{/inbox})).to_not have_been_made
    end
  end

  context 'when the quoting post is followed by local accounts' do
    before { allow(DistributionWorker).to receive(:perform_async) }

    it 'updates it without notifying those who boosted it' do
      subject.call(quote)

      expect(DistributionWorker).to have_received(:perform_async).with(quoting_status.id, { 'update' => true, 'skip_notifications' => true })
    end
  end

  context 'when the quoted post has been deleted' do
    before { status.discard }

    it 'revokes the quote without sending anything' do
      subject.call(quote.reload)

      expect(quote.reload).to be_revoked
      expect(a_request(:post, %r{/inbox})).to_not have_been_made
    end
  end
end
