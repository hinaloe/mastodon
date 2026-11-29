# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AccountInteractionPolicyConcern do
  describe '#feature_policy' do
    context 'when the account is local and has not chosen a policy' do
      it 'lets anyone feature discoverable accounts, as upstream' do
        expect(Fabricate(:account, discoverable: true).feature_policy).to eq 'public'
      end

      it 'lets followers feature discoverable locked accounts, as upstream' do
        expect(Fabricate(:account, discoverable: true, locked: true).feature_policy).to eq 'followers'
      end

      it 'lets nobody feature accounts which are not discoverable, as upstream' do
        expect(Fabricate(:account, discoverable: nil).feature_policy).to eq 'nobody'
        expect(Fabricate(:account, discoverable: false).feature_policy).to eq 'nobody'
      end
    end

    context 'when the account is local and has chosen a policy' do
      it 'returns the chosen policy regardless of discoverability' do
        expect(Fabricate(:account, discoverable: false, feature_approval_policy: Account.feature_approval_policy_for('public')).feature_policy).to eq 'public'
        expect(Fabricate(:account, discoverable: true, feature_approval_policy: Account.feature_approval_policy_for('followers')).feature_policy).to eq 'followers'
        expect(Fabricate(:account, discoverable: true, feature_approval_policy: Account.feature_approval_policy_for('nobody')).feature_policy).to eq 'nobody'
      end
    end

    it 'returns nil for remote accounts' do
      expect(Fabricate(:account, domain: 'example.com').feature_policy).to be_nil
    end
  end

  describe '.feature_approval_policy_for' do
    it 'uses the bitmaps of upstream policies' do
      expect(Account.feature_approval_policy_for('public')).to eq 0b10 << 16
      expect(Account.feature_approval_policy_for('followers')).to eq 0b100 << 16
      expect(Account.feature_approval_policy_for('nobody')).to eq 0b10000 << 16
    end

    it 'rejects unknown policies' do
      expect { Account.feature_approval_policy_for('everyone') }.to raise_error(ArgumentError)
    end
  end

  describe '#feature_policy_for_account' do
    let(:other_account) { Fabricate(:account, domain: 'example.com') }

    context 'when account is local' do
      let(:account) { Fabricate(:account, feature_approval_policy: Account.feature_approval_policy_for(policy)) }

      context 'when anyone may feature the account' do
        let(:policy) { 'public' }

        it 'returns :automatic' do
          expect(account.feature_policy_for_account(other_account)).to eq :automatic
        end

        it 'returns :denied without an account' do
          expect(account.feature_policy_for_account(nil)).to eq :denied
        end
      end

      context 'when followers may feature the account' do
        let(:policy) { 'followers' }

        it 'returns :denied for others' do
          expect(account.feature_policy_for_account(other_account)).to eq :denied
        end

        it 'returns :automatic for followers' do
          other_account.follow!(account)
          expect(account.feature_policy_for_account(other_account)).to eq :automatic
        end
      end

      context 'when nobody may feature the account' do
        let(:policy) { 'nobody' }

        it 'returns :denied, even for followers' do
          other_account.follow!(account)
          expect(account.feature_policy_for_account(other_account)).to eq :denied
        end
      end
    end

    context 'when account is remote' do
      let(:account) { Fabricate(:account, domain: 'example.com', feature_approval_policy:) }
      let(:feature_approval_policy) { (0b0101 << 16) | 0b0010 }
      let(:other_account) { Fabricate(:account) }

      context 'when no policy is available' do
        let(:feature_approval_policy) { 0 }

        context 'when both accounts are the same' do
          it 'returns :automatic' do
            expect(account.feature_policy_for_account(account)).to eq :automatic
          end
        end

        context 'with two different accounts' do
          it 'returns :missing' do
            expect(account.feature_policy_for_account(other_account)).to eq :missing
          end
        end
      end

      context 'when the other account is not following the account' do
        it 'returns :manual because of the public entry in the manual policy' do
          expect(account.feature_policy_for_account(other_account)).to eq :manual
        end
      end

      context 'when the other account is following the account' do
        before do
          other_account.follow!(account)
        end

        it 'returns :automatic because of the followers entry in the automatic policy' do
          expect(account.feature_policy_for_account(other_account)).to eq :automatic
        end
      end

      context 'when the account falls into the unknown bucket' do
        let(:feature_approval_policy) { (0b0001 << 16) | 0b0100 }

        it 'returns :unknown' do
          expect(account.feature_policy_for_account(other_account)).to eq :unknown
        end
      end
    end
  end
end
