# frozen_string_literal: true

# Who may feature an account in their collections (FEP-7aa9), stored in
# `feature_approval_policy` with the bit layout of `InteractionPolicy`, as
# Mastodon 5.0 does for remote accounts.
#
# Upstream derives the policy of local accounts from their discoverability.
# This fork lets local users choose it with the "Who can feature you in
# collections" preference, stored in the same column; until they do, or when
# they choose to follow their profile settings (the column is then 0), the
# policy is derived as upstream does.
module AccountInteractionPolicyConcern
  extend ActiveSupport::Concern

  # Who can feature a local account
  FEATURE_POLICIES = %w(public followers nobody).freeze

  # Values of the "Who can feature you in collections" preference: following
  # the profile settings as upstream does, or one of `FEATURE_POLICIES`
  FEATURE_POLICY_SETTINGS = %w(profile public followers nobody).freeze

  included do
    composed_of :feature_interaction_policy, class_name: 'InteractionPolicy', mapping: { feature_approval_policy: :bitmap }
  end

  class_methods do
    # @param policy [String] one of `FEATURE_POLICY_SETTINGS`
    # @return [Integer] the bitmap to store in `feature_approval_policy`
    def feature_approval_policy_for(policy)
      case policy.to_s
      when 'profile'
        0
      when 'public'
        InteractionPolicy::POLICY_FLAGS[:public] << 16
      when 'followers'
        InteractionPolicy::POLICY_FLAGS[:followers] << 16
      when 'nobody'
        # This is what upstream's parser stores for a policy only allowing the
        # account itself, and it is not 0, which means "not chosen"
        InteractionPolicy::POLICY_FLAGS[:disabled] << 16
      else
        raise ArgumentError, "Unknown feature policy: #{policy}"
      end
    end
  end

  # The policy of a local account, one of `FEATURE_POLICIES`
  def feature_policy
    return unless local?

    if feature_approval_policy.zero?
      # Upstream's policy: discoverable accounts can be featured by anyone,
      # or by their followers when they are locked
      return 'nobody' unless discoverable?

      return locked? ? 'followers' : 'public'
    end

    automatic_policy = feature_interaction_policy.automatic

    if automatic_policy.public?
      'public'
    elsif automatic_policy.followers?
      'followers'
    else
      'nobody'
    end
  end

  # The "Who can feature you in collections" preference of a local account,
  # one of `FEATURE_POLICY_SETTINGS`
  def feature_policy_setting
    return unless local?
    return 'profile' if feature_approval_policy.zero?

    feature_policy
  end

  # Returns `:automatic`, `:manual`, `:unknown`, `:missing` or `:denied`
  def feature_policy_for_account(other_account)
    return :denied if other_account.nil?
    return local_feature_policy_for_account(other_account) if local?

    # Post author is always allowed to feature themselves
    return :automatic if id == other_account.id
    return :missing if feature_approval_policy.zero?

    automatic_policy = feature_interaction_policy.automatic
    following_self = nil
    followed_by_self = nil

    return :automatic if automatic_policy.public?

    if automatic_policy.followers?
      following_self = followed_by?(other_account)
      return :automatic if following_self
    end

    if automatic_policy.following?
      followed_by_self = following?(other_account)
      return :automatic if followed_by_self
    end

    # We don't know we are allowed by the automatic policy, considering the manual one
    manual_policy = feature_interaction_policy.manual

    return :manual if manual_policy.public?

    if manual_policy.followers?
      following_self = followed_by?(other_account) if following_self.nil?
      return :manual if following_self
    end

    if manual_policy.following?
      followed_by_self = following?(other_account) if followed_by_self.nil?
      return :manual if followed_by_self
    end

    return :unknown if [automatic_policy, manual_policy].any?(&:unsupported_policy?)

    :denied
  end

  def featureable_by?(other_account)
    feature_policy_for_account(other_account).in?(%i(automatic manual))
  end

  private

  def local_feature_policy_for_account(other_account)
    case feature_policy
    when 'public'
      :automatic
    when 'followers'
      id == other_account.id || followed_by?(other_account) ? :automatic : :denied
    else
      :denied
    end
  end
end
