# frozen_string_literal: true

require 'rails_helper'
require 'pundit/rspec'

RSpec.describe StatusPolicy, type: :model do
  subject { described_class }

  let(:admin) { Fabricate(:user, admin: true) }
  let(:alice) { Fabricate(:account, username: 'alice') }
  let(:bob) { Fabricate(:account, username: 'bob') }
  let(:status) { Fabricate(:status, account: alice) }

  permissions :show?, :reblog? do
    it 'grants access when no viewer' do
      expect(subject).to permit(nil, status)
    end

    it 'denies access when viewer is blocked' do
      block = Fabricate(:block)
      status.visibility = :private
      status.account = block.target_account

      expect(subject).to_not permit(block.account, status)
    end
  end

  permissions :show? do
    it 'grants access when direct and account is viewer' do
      status.visibility = :direct

      expect(subject).to permit(status.account, status)
    end

    it 'grants access when direct and viewer is mentioned' do
      status.visibility = :direct
      status.mentions = [Fabricate(:mention, account: alice)]

      expect(subject).to permit(alice, status)
    end

    it 'denies access when direct and viewer is not mentioned' do
      viewer = Fabricate(:account)
      status.visibility = :direct

      expect(subject).to_not permit(viewer, status)
    end

    it 'grants access when private and account is viewer' do
      status.visibility = :private

      expect(subject).to permit(status.account, status)
    end

    it 'grants access when private and account is following viewer' do
      follow = Fabricate(:follow)
      status.visibility = :private
      status.account = follow.target_account

      expect(subject).to permit(follow.account, status)
    end

    it 'grants access when private and viewer is mentioned' do
      status.visibility = :private
      status.mentions = [Fabricate(:mention, account: alice)]

      expect(subject).to permit(alice, status)
    end

    it 'denies access when private and viewer is not mentioned or followed' do
      viewer = Fabricate(:account)
      status.visibility = :private

      expect(subject).to_not permit(viewer, status)
    end
  end

  permissions :reblog? do
    it 'denies access when private' do
      viewer = Fabricate(:account)
      status.visibility = :private

      expect(subject).to_not permit(viewer, status)
    end

    it 'denies access when direct' do
      viewer = Fabricate(:account)
      status.visibility = :direct

      expect(subject).to_not permit(viewer, status)
    end
  end

  permissions :destroy?, :unreblog? do
    it 'grants access when account is deleter' do
      expect(subject).to permit(status.account, status)
    end

    it 'grants access when account is admin' do
      expect(subject).to permit(admin.account, status)
    end

    it 'denies access when account is not deleter' do
      expect(subject).to_not permit(bob, status)
    end

    it 'denies access when no deleter' do
      expect(subject).to_not permit(nil, status)
    end
  end

  permissions :favourite? do
    it 'grants access when viewer is not blocked' do
      follow         = Fabricate(:follow)
      status.account = follow.target_account

      expect(subject).to permit(follow.account, status)
    end

    it 'denies when viewer is blocked' do
      block          = Fabricate(:block)
      status.account = block.target_account

      expect(subject).to_not permit(block.account, status)
    end
  end

  permissions :quote? do
    let(:status) { Fabricate(:status, account: alice, quote_approval_policy: InteractionPolicy::POLICY_FLAGS[:public] << 16) }

    it 'grants access when the policy allows anyone' do
      expect(subject).to permit(bob, status)
    end

    it 'denies access when there is no viewer' do
      expect(subject).to_not permit(nil, status)
    end

    it 'grants access to the author even if nobody else is allowed' do
      status.update!(quote_approval_policy: 0)

      expect(subject).to permit(alice, status)
    end

    it 'denies access to others if nobody else is allowed' do
      status.update!(quote_approval_policy: 0)

      expect(subject).to_not permit(bob, status)
    end

    it 'grants access to followers when only followers are allowed' do
      status.update!(quote_approval_policy: InteractionPolicy::POLICY_FLAGS[:followers] << 16)
      bob.follow!(alice)

      expect(subject).to permit(bob, status)
    end

    it 'denies access to non-followers when only followers are allowed' do
      status.update!(quote_approval_policy: InteractionPolicy::POLICY_FLAGS[:followers] << 16)

      expect(subject).to_not permit(bob, status)
    end

    it 'denies access when the viewer blocks the author' do
      bob.block!(alice)

      expect(subject).to_not permit(bob, status)
    end

    it 'denies access when the author blocks the viewer' do
      alice.block!(bob)

      expect(subject).to_not permit(bob, status)
    end

    it 'denies access to a followers-only post even for followers' do
      status.update!(visibility: :private, quote_approval_policy: InteractionPolicy::POLICY_FLAGS[:followers] << 16)
      bob.follow!(alice)

      expect(subject).to_not permit(bob, status)
    end

    it 'denies access to a direct post even when mentioned' do
      status.update!(visibility: :direct)
      status.mentions.create!(account: bob)

      expect(subject).to_not permit(bob, status)
    end
  end

  permissions :index? do
    it 'grants access if staff' do
      expect(subject).to permit(admin.account)
    end

    it 'denies access unless staff' do
      expect(subject).to_not permit(alice)
    end
  end

  permissions :update? do
    it 'grants access if staff' do
      expect(subject).to permit(admin.account, status)
    end

    it 'grants access if owner' do
      expect(subject).to permit(status.account, status)
    end

    it 'denies access unless staff' do
      expect(subject).to_not permit(bob, status)
    end
  end
end
