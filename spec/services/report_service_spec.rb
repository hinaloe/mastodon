require 'rails_helper'

RSpec.describe ReportService, type: :service do
  subject { described_class.new }

  let(:source_account) { Fabricate(:account) }
  let(:target_account) { Fabricate(:account) }

  context 'with a local account' do
    it 'has a uri' do
      report = subject.call(source_account, target_account)
      expect(report.uri).to_not be_nil
    end
  end

  context 'for a remote account' do
    let(:remote_account) { Fabricate(:account, domain: 'example.com', protocol: :activitypub, inbox_url: 'http://example.com/inbox') }

    before do
      stub_request(:post, 'http://example.com/inbox').to_return(status: 200)
    end

    it 'sends ActivityPub payload when forward is true' do
      subject.call(source_account, remote_account, forward: true)
      expect(a_request(:post, 'http://example.com/inbox')).to have_been_made
    end

    it 'does not send anything when forward is false' do
      subject.call(source_account, remote_account, forward: false)
      expect(a_request(:post, 'http://example.com/inbox')).to_not have_been_made
    end

    it 'has an uri' do
      report = subject.call(source_account, remote_account, forward: true)
      expect(report.uri).to_not be_nil
    end

    context 'when reporting a reply' do
      let(:remote_thread_account) { Fabricate(:account, domain: 'foo.com', protocol: :activitypub, inbox_url: 'http://foo.com/inbox') }
      let(:reported_status) { Fabricate(:status, account: remote_account, thread: Fabricate(:status, account: remote_thread_account)) }

      before do
        stub_request(:post, 'http://foo.com/inbox').to_return(status: 200)
      end

      it 'forwards to both servers when both are chosen' do
        subject.call(source_account, remote_account, status_ids: [reported_status.id], forward: true, forward_to_domains: [remote_account.domain, remote_thread_account.domain])
        expect(a_request(:post, 'http://foo.com/inbox')).to have_been_made
        expect(a_request(:post, 'http://example.com/inbox')).to have_been_made
      end

      it 'forwards only to the replied-to server when only it is chosen' do
        report = subject.call(source_account, remote_account, status_ids: [reported_status.id], forward: true, forward_to_domains: [remote_thread_account.domain])
        expect(a_request(:post, 'http://foo.com/inbox')).to have_been_made
        expect(a_request(:post, 'http://example.com/inbox')).to_not have_been_made
        expect(report.forwarded).to be false
      end

      context 'when the replied-to account is on the same server, which has a shared inbox' do
        let(:remote_account) { Fabricate(:account, domain: 'example.com', protocol: :activitypub, inbox_url: 'http://example.com/inbox', shared_inbox_url: 'http://example.com/shared') }
        let(:remote_thread_account) { Fabricate(:account, domain: 'example.com', protocol: :activitypub, inbox_url: 'http://example.com/other-inbox', shared_inbox_url: 'http://example.com/shared') }

        before do
          stub_request(:post, 'http://example.com/shared').to_return(status: 200)
        end

        it 'forwards the report only once' do
          subject.call(source_account, remote_account, status_ids: [reported_status.id], forward: true)
          expect(a_request(:post, 'http://example.com/inbox')).to have_been_made.once
          expect(a_request(:post, 'http://example.com/shared')).to_not have_been_made
        end
      end

      it 'forwards only to the origin server by default' do
        subject.call(source_account, remote_account, status_ids: [reported_status.id], forward: true)
        expect(a_request(:post, 'http://foo.com/inbox')).to_not have_been_made
        expect(a_request(:post, 'http://example.com/inbox')).to have_been_made
      end
    end
  end

  context 'when the reported status is a DM' do
    let(:target_account) { Fabricate(:account) }
    let(:status) { Fabricate(:status, account: target_account, visibility: :direct) }

    let(:report) { described_class.new.call(source_account, target_account, status_ids: [status.id]) }

    context 'when it is addressed to the reporter' do
      before do
        status.mentions.create(account: source_account)
      end

      it 'creates a report' do
        expect { report }.to change { target_account.targeted_reports.count }.from(0).to(1)
      end
    end

    context 'when it is not addressed to the reporter' do
      it 'errors out' do
        expect { report }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end
  end

  context 'when other reports already exist for the same target' do
    let!(:target_account) { Fabricate(:account) }
    let!(:other_report)   { Fabricate(:report, target_account: target_account) }

    subject do
      -> {  described_class.new.call(source_account, target_account) }
    end

    before do
      ActionMailer::Base.deliveries.clear
      source_account.user.settings.notification_emails['report'] = true
    end

    it 'does not send an e-mail' do
      is_expected.to_not change(ActionMailer::Base.deliveries, :count).from(0)
    end
  end
end
