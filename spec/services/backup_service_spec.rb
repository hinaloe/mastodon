# frozen_string_literal: true

require 'rails_helper'

RSpec.describe BackupService, type: :service do
  subject { described_class.new }

  let!(:user)   { Fabricate(:user) }
  let!(:backup) { Fabricate(:backup, user: user) }

  before do
    Fabricate(:status, account: user.account, text: 'Hello', visibility: :public)
  end

  it 'marks the backup as processed' do
    expect { subject.call(backup) }.to change { backup.reload.processed }.from(false).to(true)
  end

  context 'when a status replies to a remote status whose URI is not a valid IRI' do
    before do
      remote_account = Fabricate(:account, domain: 'example.com', uri: 'https://example.com/users/bob')
      remote_status  = Fabricate(:status, account: remote_account, uri: 'https://example.com/users/bob/statuses/1 2', url: 'https://example.com/@bob/1')
      Fabricate(:status, account: user.account, text: 'Reply', visibility: :public, thread: remote_status)
    end

    it 'marks the backup as processed' do
      expect { subject.call(backup) }.to change { backup.reload.processed }.from(false).to(true)
    end
  end
end
