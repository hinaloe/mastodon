# frozen_string_literal: true

require 'rails_helper'

describe PermalinkRedirector do
  describe '#redirect_url' do
    before do
      account = Fabricate(:account, username: 'alice', id: 1)
      Fabricate(:status, account: account, id: 123)
    end

    it 'returns path for legacy account links' do
      redirector = described_class.new('web/accounts/1')
      expect(redirector.redirect_path).to eq 'https://cb6e6126.ngrok.io/@alice'
    end

    it 'returns path for legacy status links' do
      redirector = described_class.new('web/statuses/123')
      expect(redirector.redirect_path).to eq 'https://cb6e6126.ngrok.io/@alice/123'
    end

    it 'returns path for legacy tag links' do
      redirector = described_class.new('web/timelines/tag/hoge')
      expect(redirector.redirect_path).to eq '/tags/hoge'
    end

    it 'returns path for pretty account links' do
      redirector = described_class.new('web/@alice')
      expect(redirector.redirect_path).to eq 'https://cb6e6126.ngrok.io/@alice'
    end

    it 'returns path for pretty status links' do
      redirector = described_class.new('web/@alice/123')
      expect(redirector.redirect_path).to eq 'https://cb6e6126.ngrok.io/@alice/123'
    end

    it 'returns path for pretty tag links' do
      redirector = described_class.new('web/tags/hoge')
      expect(redirector.redirect_path).to eq '/tags/hoge'
    end

    # See GHSA-38fc-4fgh-83hr: a path that matches no record must not turn
    # into a URL on another host. Links to remote accounts and statuses do
    # redirect to their URL on the remote server, as upstream does.
    it 'returns nil for paths with an empty segment' do
      expect(described_class.new('/web//evil.example/x.json').redirect_path).to be_nil
      expect(described_class.new('/web///evil.example/x.json').redirect_path).to be_nil
      expect(described_class.new('/web/tags//evil.example').redirect_path).to be_nil
    end

    it 'keeps tag links on this server when the name contains slashes' do
      expect(described_class.new('/web/tags/%2F%2Fevil.example').redirect_path).to eq '/tags/%2F%2Fevil.example'
      expect(described_class.new('/web/timelines/tag/https:%2F%2Fevil.example').redirect_path).to eq '/tags/https:%2F%2Fevil.example'
    end
  end
end
