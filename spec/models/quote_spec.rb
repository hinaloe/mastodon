# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Quote do
  let(:account) { Fabricate(:account, domain: 'example.com') }
  let(:quoted_account) { Fabricate(:account, domain: 'quoted.example.com') }
  let(:status) { Fabricate(:status, account: account) }
  let(:quoted_status) { Fabricate(:status, account: quoted_account) }

  describe 'validations' do
    it 'sets the accounts from the statuses' do
      quote = described_class.create!(status: status, quoted_status: quoted_status)

      expect(quote).to have_attributes(account: account, quoted_account: quoted_account, state: 'pending')
    end

    it 'is invalid when quoting a reblog' do
      reblog = Fabricate(:status, account: quoted_account, reblog: Fabricate(:status))
      quote = described_class.new(status: status, quoted_status: reblog)

      expect(quote).to_not be_valid
      expect(quote.errors.details[:quoted_status_id]).to include(error: :reblog_unallowed)
    end

    it 'is invalid when quoting a private post of someone else' do
      private_status = Fabricate(:status, account: quoted_account, visibility: :private)
      quote = described_class.new(status: status, quoted_status: private_status)

      expect(quote).to_not be_valid
      expect(quote.errors.details[:quoted_status_id]).to include(error: :visibility_mismatch)
    end

    it 'is valid when quoting a private post of the same account' do
      private_status = Fabricate(:status, account: account, visibility: :private)

      expect(described_class.new(status: status, quoted_status: private_status)).to be_valid
    end

    it 'sets the id of the request of a local post quoting a remote one' do
      local_status = Fabricate(:status)
      quote = described_class.create!(status: local_status, quoted_status: quoted_status)

      expect(quote.activity_uri).to start_with("#{ActivityPub::TagManager.instance.uri_for(local_status.account)}/quote_requests/")
    end

    it 'does not set the id of a request for other quotes' do
      local_status = Fabricate(:status)

      expect(described_class.create!(status: local_status, quoted_status: Fabricate(:status)).activity_uri).to be_nil
      expect(described_class.create!(status: status, quoted_status: quoted_status).activity_uri).to be_nil
    end

    it 'is valid without a quoted post' do
      expect(described_class.new(status: status, quoted_status: nil)).to be_valid
    end
  end

  describe 'ids' do
    it 'uses timestamp-based ids, which are not sequential' do
      quote = Fabricate(:quote)

      expect(quote.id).to be > Mastodon::Snowflake.id_at(1.minute.ago, with_random: false)
    end
  end

  describe '#accept!' do
    let(:quote) { described_class.create!(status: status, quoted_status: quoted_status) }

    it 'stores the approval URI it was given' do
      quote.accept!(approval_uri: 'https://quoted.example.com/approvals/1')

      expect(quote.reload).to have_attributes(state: 'accepted', approval_uri: 'https://quoted.example.com/approvals/1')
    end
  end

  describe '#accept! of a revoked quote' do
    it 'keeps a quote of a local post revoked' do
      quote = described_class.create!(status: status, quoted_status: Fabricate(:status), state: :revoked)

      expect(quote.accept!).to be false
      expect(quote.reload.state).to eq 'revoked'
    end

    it 'accepts a quote of a remote post again' do
      quote = described_class.create!(status: status, quoted_status: quoted_status, state: :revoked)

      quote.accept!(approval_uri: 'https://quoted.example.com/approvals/2')

      expect(quote.reload).to have_attributes(state: 'accepted', approval_uri: 'https://quoted.example.com/approvals/2')
    end
  end

  describe '#reject!' do
    it 'revokes an accepted quote' do
      quote = described_class.create!(status: status, quoted_status: quoted_status, state: :accepted, approval_uri: 'https://quoted.example.com/approvals/1')

      quote.reject!

      expect(quote.reload).to have_attributes(state: 'revoked', approval_uri: nil)
    end

    it 'rejects a pending quote' do
      quote = described_class.create!(status: status, quoted_status: quoted_status)

      quote.reject!

      expect(quote.reload.state).to eq 'rejected'
    end
  end

  describe '#acceptable?' do
    it 'is true for pending FEP-044f quotes' do
      expect(described_class.new(state: :pending, legacy: false).acceptable?).to be true
    end

    it 'is false for pending legacy quotes' do
      expect(described_class.new(state: :pending, legacy: true).acceptable?).to be false
    end

    it 'is true for accepted legacy quotes' do
      expect(described_class.new(state: :accepted, legacy: true).acceptable?).to be true
    end
  end

  describe 'Status associations' do
    it 'destroys the quote with the quoting post and nullifies it with the quoted post' do
      quote = described_class.create!(status: status, quoted_status: quoted_status)
      other_quote = described_class.create!(status: Fabricate(:status, account: account), quoted_status: quoted_status)

      quoted_status.destroy!
      expect(other_quote.reload.quoted_status_id).to be_nil

      status.destroy!
      expect { quote.reload }.to raise_error(ActiveRecord::RecordNotFound)
    end

    it 'allows a quote post without text' do
      quoting = Fabricate.build(:status, account: account, text: '')
      quoting.quote = described_class.new(quoted_status: quoted_status)

      expect(quoting).to be_valid
    end
  end

  describe 'quotes_count of the quoted post' do
    it 'counts quotes once they are accepted' do
      quote = described_class.create!(status: status, quoted_status: quoted_status)
      expect(quoted_status.reload.quotes_count).to eq 0

      quote.accept!
      expect(quoted_status.reload.quotes_count).to eq 1

      quote.accept!
      expect(quoted_status.reload.quotes_count).to eq 1
    end

    it 'counts quotes created as accepted' do
      described_class.create!(status: status, quoted_status: quoted_status, state: :accepted)

      expect(quoted_status.reload.quotes_count).to eq 1
    end

    it 'does not count rejected quotes, nor uncount pending quotes being rejected' do
      described_class.create!(status: Fabricate(:status, account: account), quoted_status: quoted_status, state: :accepted)
      described_class.create!(status: status, quoted_status: quoted_status).reject!

      expect(quoted_status.reload.quotes_count).to eq 1
    end

    it 'uncounts revoked quotes' do
      quote = described_class.create!(status: status, quoted_status: quoted_status, state: :accepted)
      quote.reject!

      expect(quoted_status.reload.quotes_count).to eq 0
    end

    it 'uncounts quotes whose quoting post is deleted' do
      described_class.create!(status: status, quoted_status: quoted_status, state: :accepted)
      status.destroy!

      expect(quoted_status.reload.quotes_count).to eq 0
    end

    it 'moves the count when the quoted post of an accepted quote changes' do
      other_quoted_status = Fabricate(:status, account: quoted_account)
      quote = described_class.create!(status: status, quoted_status: quoted_status, state: :accepted)
      quote.update!(quoted_status: other_quoted_status)

      expect(quoted_status.reload.quotes_count).to eq 0
      expect(other_quoted_status.reload.quotes_count).to eq 1
    end
  end
end
