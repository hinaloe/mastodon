# frozen_string_literal: true

# == Schema Information
#
# Table name: quotes
#
#  id                :bigint(8)        not null, primary key
#  account_id        :bigint(8)        not null
#  status_id         :bigint(8)        not null
#  quoted_status_id  :bigint(8)
#  quoted_account_id :bigint(8)
#  state             :integer          default("pending"), not null
#  legacy            :boolean          default(FALSE), not null
#  approval_uri      :string
#  activity_uri      :string
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#

# A post quoting another post (FEP-044f). The quote is shown once the quoted
# account approved it: at once for quotes of local posts, through a
# `QuoteRequest` for local posts quoting remote ones.
class Quote < ApplicationRecord
  include Paginable

  enum :state,
       { pending: 0, accepted: 1, rejected: 2, revoked: 3, deleted: 4 },
       validate: true

  belongs_to :status
  belongs_to :quoted_status, class_name: 'Status', optional: true

  belongs_to :account
  belongs_to :quoted_account, class_name: 'Account', optional: true

  has_one :notification, as: :activity, dependent: :destroy

  before_validation :set_accounts
  before_validation :set_activity_uri, on: :create, if: :requested_from_remote?
  validates :activity_uri, presence: true, if: :requested_from_remote?
  validates :approval_uri, absence: true, if: -> { quoted_account&.local? }
  validate :validate_visibility
  validate :validate_original_quoted_status

  after_commit :reset_parent_cache!
  after_create_commit :increment_quotes_count!, if: :accepted?
  after_update_commit :update_quotes_count!
  after_destroy_commit :decrement_quotes_count!, if: :accepted?

  # The approval URI is only stored once it has been verified, so that an
  # unverified post cannot claim somebody else's authorization
  def accept!(approval_uri: nil)
    # A quote of a local post its author revoked stays revoked
    return false if revoked? && quoted_account&.local?

    if approval_uri.present?
      update!(state: :accepted, approval_uri: approval_uri)
    else
      update!(state: :accepted)
    end
  end

  def reject!
    if accepted?
      update!(state: :revoked, approval_uri: nil)
    elsif !revoked?
      update!(state: :rejected, approval_uri: nil)
    end
  end

  # Quotes that do not use FEP-044f (e.g. `_misskey_quote`) are only
  # displayed as quotes if they have been approved
  def acceptable?
    accepted? || !legacy?
  end

  # Gives the quoted account access to a quoting post they could not see
  # otherwise, such as a followers-only one, once they approved the quote
  def ensure_quoted_access
    status.mentions.create!(account: quoted_account, silent: true)
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    nil
  end

  # Activities about quotes, such as the deletion of a `QuoteAuthorization`,
  # are always signed
  def sign?
    true
  end

  private

  def reset_parent_cache!
    Rails.cache.delete("statuses/#{status_id}") if status_id.present?
  end

  # Unlike upstream, which also decrements the count when a pending quote is
  # rejected, only accepted quotes are counted, including when the quoted
  # post of a quote changes
  def update_quotes_count!
    return unless saved_change_to_state? || saved_change_to_quoted_status_id?

    previous_quoted_status_id = attribute_before_last_save(:quoted_status_id)
    Status.find_by(id: previous_quoted_status_id)&.decrement_count!(:quotes_count) if attribute_before_last_save(:state) == 'accepted' && previous_quoted_status_id.present?
    quoted_status&.increment_count!(:quotes_count) if accepted?
  end

  def increment_quotes_count!
    quoted_status&.increment_count!(:quotes_count)
  end

  def decrement_quotes_count!
    Status.find_by(id: quoted_status_id)&.decrement_count!(:quotes_count) if quoted_status_id.present?
  end

  def set_accounts
    # The quoting post is not loaded when it has been soft-deleted
    self.account = status.account if status.present?
    self.quoted_account = quoted_status&.account
  end

  # Local posts quoting remote ones are approved through a `QuoteRequest`,
  # whose id is stored to match the `Accept` or `Reject` answering it
  def requested_from_remote?
    account&.local? && quoted_account.present? && !quoted_account.local?
  end

  def set_activity_uri
    self.activity_uri ||= [ActivityPub::TagManager.instance.uri_for(account), '/quote_requests/', SecureRandom.uuid].join
  end

  def validate_visibility
    return if account_id == quoted_account_id || quoted_status.nil? || quoted_status.distributable?

    errors.add(:quoted_status_id, :visibility_mismatch)
  end

  def validate_original_quoted_status
    errors.add(:quoted_status_id, :reblog_unallowed) if quoted_status&.reblog?
  end
end
