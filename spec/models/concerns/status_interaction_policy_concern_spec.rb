# frozen_string_literal: true

require 'rails_helper'

RSpec.describe StatusInteractionPolicyConcern do
  let(:status) { Fabricate(:status, quote_approval_policy: (0b0101 << 16) | 0b0010) }

  describe '.quote_approval_policy_for' do
    it 'returns the expected bitmaps' do
      expect(Status.quote_approval_policy_for('public')).to eq InteractionPolicy::POLICY_FLAGS[:public] << 16
      expect(Status.quote_approval_policy_for('followers')).to eq InteractionPolicy::POLICY_FLAGS[:followers] << 16
      expect(Status.quote_approval_policy_for('nobody')).to eq 0
    end

    it 'raises on unknown values' do
      expect { Status.quote_approval_policy_for('everyone') }.to raise_error ArgumentError
    end
  end

  describe '#quote_policy_as_keys' do
    it 'returns the expected values' do
      expect(status.quote_policy_as_keys(:automatic)).to eq ['unsupported_policy', 'followers']
      expect(status.quote_policy_as_keys(:manual)).to eq ['public']
    end
  end

  describe '#quote_policy_for_account' do
    let(:account) { Fabricate(:account) }

    context 'when the account is the author' do
      let(:status) { Fabricate(:status, account: account, quote_approval_policy: 0) }

      it 'returns :automatic' do
        expect(status.quote_policy_for_account(account)).to eq :automatic
      end

      context 'when it is a reblog' do
        let(:status) { Fabricate(:status, account: account, quote_approval_policy: 0, reblog: Fabricate(:status)) }

        it 'returns :denied' do
          expect(status.quote_policy_for_account(account)).to eq :denied
        end
      end
    end

    context 'when there is no account' do
      it 'returns :denied' do
        expect(status.quote_policy_for_account(nil)).to eq :denied
      end
    end

    context 'when the account is not following the user' do
      it 'returns :manual because of the public entry in the manual policy' do
        expect(status.quote_policy_for_account(account)).to eq :manual
      end
    end

    context 'when the account is following the user' do
      before do
        account.follow!(status.account)
      end

      it 'returns :automatic because of the followers entry in the automatic policy' do
        expect(status.quote_policy_for_account(account)).to eq :automatic
      end
    end

    context 'when the account falls into the unknown bucket' do
      let(:status) { Fabricate(:status, quote_approval_policy: (0b0001 << 16) | 0b0100) }

      it 'returns :unknown' do
        expect(status.quote_policy_for_account(account)).to eq :unknown
      end
    end

    context 'when nobody but the author may quote' do
      let(:status) { Fabricate(:status, quote_approval_policy: 0) }

      it 'returns :denied' do
        expect(status.quote_policy_for_account(account)).to eq :denied
      end
    end
  end

  describe 'downgrading the policy of posts that cannot be quoted' do
    let(:policy) { InteractionPolicy::POLICY_FLAGS[:public] << 16 }

    it 'keeps the policy of public and unlisted local posts' do
      expect(Fabricate(:status, visibility: :public, quote_approval_policy: policy).quote_approval_policy).to eq policy
      expect(Fabricate(:status, visibility: :unlisted, quote_approval_policy: policy).quote_approval_policy).to eq policy
    end

    it 'clears the policy of private and direct local posts' do
      expect(Fabricate(:status, visibility: :private, quote_approval_policy: policy).quote_approval_policy).to eq 0
      expect(Fabricate(:status, visibility: :direct, quote_approval_policy: policy).quote_approval_policy).to eq 0
    end

    it 'does not touch remote posts' do
      remote_status = Fabricate(:status, account: Fabricate(:account, domain: 'example.com'), uri: 'https://example.com/1', visibility: :private, quote_approval_policy: policy)
      expect(remote_status.quote_approval_policy).to eq policy
    end
  end
end
