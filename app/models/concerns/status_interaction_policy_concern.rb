# frozen_string_literal: true

# Who may quote a post (FEP-044f), as Mastodon 4.5 and later store it: the
# upper 16 bits of `quote_approval_policy` hold the flags of
# `InteractionPolicy::POLICY_FLAGS` granted automatic approval, the lower 16
# bits those granted manual approval. Local posts only use automatic approval.
module StatusInteractionPolicyConcern
  extend ActiveSupport::Concern

  # Values of the "Who can quote your posts" setting
  QUOTE_POLICIES = %w(public followers nobody).freeze

  included do
    composed_of :quote_interaction_policy, class_name: 'InteractionPolicy', mapping: { quote_approval_policy: :bitmap }

    # Private and direct local posts can never be quoted by others
    before_validation :downgrade_quote_policy, if: -> { local? && !distributable? }
  end

  class_methods do
    # @param policy [String] one of `QUOTE_POLICIES`
    # @return [Integer] the bitmap to store in `quote_approval_policy`
    def quote_approval_policy_for(policy)
      case policy.to_s
      when 'public'
        InteractionPolicy::POLICY_FLAGS[:public] << 16
      when 'followers'
        InteractionPolicy::POLICY_FLAGS[:followers] << 16
      when 'nobody'
        0
      else
        raise ArgumentError, "Unknown quote policy: #{policy}"
      end
    end
  end

  def quote_policy_as_keys(kind)
    raise ArgumentError unless kind.in?(%i(automatic manual))

    sub_policy = quote_interaction_policy.send(kind)
    sub_policy.as_keys
  end

  # Returns `:automatic`, `:manual`, `:unknown` or `:denied`
  #
  # `preloaded_relations` may give whether `other_account` follows the author
  # (`:following`) and the author follows `other_account` (`:followed_by`),
  # as maps of author ids, to avoid querying them for each post
  def quote_policy_for_account(other_account, preloaded_relations: {})
    return :denied if other_account.nil? || direct_visibility? || reblog?

    following_author = preloaded_relations[:following] ? preloaded_relations[:following].key?(account_id) : nil
    followed_by_author = preloaded_relations[:followed_by] ? preloaded_relations[:followed_by].key?(account_id) : nil

    # Post author is always allowed to quote themselves
    return :automatic if account_id == other_account.id

    automatic_policy = quote_interaction_policy.automatic

    return :automatic if automatic_policy.public?

    if automatic_policy.followers?
      following_author = other_account.following?(account) if following_author.nil?
      return :automatic if following_author
    end

    if automatic_policy.following?
      followed_by_author = account.following?(other_account) if followed_by_author.nil?
      return :automatic if followed_by_author
    end

    # We don't know we are allowed by the automatic policy, considering the manual one
    manual_policy = quote_interaction_policy.manual

    return :manual if manual_policy.public?

    if manual_policy.followers?
      following_author = other_account.following?(account) if following_author.nil?
      return :manual if following_author
    end

    if manual_policy.following?
      followed_by_author = account.following?(other_account) if followed_by_author.nil?
      return :manual if followed_by_author
    end

    return :unknown if [automatic_policy, manual_policy].any?(&:unsupported_policy?)

    :denied
  end

  def downgrade_quote_policy
    self.quote_approval_policy = 0
  end
end
