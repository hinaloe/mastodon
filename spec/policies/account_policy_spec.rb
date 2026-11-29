# frozen_string_literal: true

require 'rails_helper'
require 'pundit/rspec'

RSpec.describe AccountPolicy do
  let(:subject) { described_class }
  let(:admin)   { Fabricate(:user, admin: true).account }
  let(:john)    { Fabricate(:account) }
  let(:alice)   { Fabricate(:account) }

  permissions :index? do
    context 'staff' do
      it 'permits' do
        expect(subject).to permit(admin)
      end
    end

    context 'not staff' do
      it 'denies' do
        expect(subject).to_not permit(john)
      end
    end
  end

  permissions :show?, :unsilence?, :unsensitive?, :remove_avatar?, :remove_header? do
    context 'staff' do
      it 'permits' do
        expect(subject).to permit(admin, alice)
      end
    end

    context 'not staff' do
      it 'denies' do
        expect(subject).to_not permit(john, alice)
      end
    end
  end

  permissions :unsuspend?, :unblock_email? do
    before do
      alice.suspend!
    end

    context 'staff' do
      it 'permits' do
        expect(subject).to permit(admin, alice)
      end
    end

    context 'not staff' do
      it 'denies' do
        expect(subject).to_not permit(john, alice)
      end
    end
  end

  permissions :redownload?, :subscribe?, :unsubscribe? do
    context 'admin' do
      it 'permits' do
        expect(subject).to permit(admin)
      end
    end

    context 'not admin' do
      it 'denies' do
        expect(subject).to_not permit(john)
      end
    end
  end

  permissions :suspend?, :silence? do
    let(:staff) { Fabricate(:user, admin: true).account }

    context 'staff' do
      context 'record is staff' do
        it 'denies' do
          expect(subject).to_not permit(admin, staff)
        end
      end

      context 'record is not staff' do
        it 'permits' do
          expect(subject).to permit(admin, john)
        end
      end
    end

    context 'not staff' do
      it 'denies' do
        expect(subject).to_not permit(john, Account)
      end
    end
  end

  permissions :memorialize? do
    let(:other_admin) { Fabricate(:user, admin: true).account }

    context 'admin' do
      context 'record is admin' do
        it 'denies' do
          expect(subject).to_not permit(admin, other_admin)
        end
      end

      context 'record is not admin' do
        it 'permits' do
          expect(subject).to permit(admin, john)
        end
      end
    end

    context 'not admin' do
      it 'denies' do
        expect(subject).to_not permit(john, Account)
      end
    end
  end

  permissions :feature? do
    let(:remote) { Fabricate(:account, domain: 'example.com') }
    let(:local) { Fabricate(:account, feature_approval_policy: Account.feature_approval_policy_for('public')) }

    context 'when account is featureable' do
      it 'permits' do
        expect(subject).to permit(remote, local)
      end
    end

    context 'when account is not featureable' do
      before { local.update!(feature_approval_policy: Account.feature_approval_policy_for('nobody')) }

      it 'denies' do
        expect(subject).to_not permit(remote, local)
      end
    end

    context 'when account is blocked' do
      before { local.block!(remote) }

      it 'denies' do
        expect(subject).to_not permit(remote, local)
      end
    end

    context 'when account is blocking' do
      before { remote.block!(local) }

      it 'denies' do
        expect(subject).to_not permit(remote, local)
      end
    end

    context 'when the domain of the account is blocked' do
      before { local.block_domain!('example.com') }

      it 'denies' do
        expect(subject).to_not permit(remote, local)
      end
    end
  end

  permissions :index_collections? do
    it 'permits when no user is given' do
      expect(subject).to permit(nil, john)
    end

    it 'permits unblocked users' do
      expect(subject).to permit(john, john)
      expect(subject).to permit(alice, john)
    end

    it 'denies blocked users' do
      john.block!(alice)

      expect(subject).to_not permit(alice, john)
    end
  end

  permissions :index_featured_in_collections? do
    it 'only permits the account itself' do
      expect(subject).to permit(john, john)
      expect(subject).to_not permit(alice, john)
      expect(subject).to_not permit(nil, john)
    end
  end
end
