# frozen_string_literal: true

# == Schema Information
#
# Table name: collection_items
#
#  id                        :bigint(8)        not null, primary key
#  collection_id             :bigint(8)        not null
#  account_id                :bigint(8)
#  position                  :integer          default(1), not null
#  object_uri                :string
#  approval_uri              :string
#  activity_uri              :string
#  uri                       :string
#  approval_last_verified_at :datetime
#  state                     :integer          default("pending"), not null
#  created_at                :datetime         not null
#  updated_at                :datetime         not null
#

# An account featured in a collection (FEP-7aa9), as in Mastodon 5.0. An
# item of a remote collection featuring a local account is the consent this
# account gave to the author of the collection, which is served as a
# `FeatureAuthorization`.
class CollectionItem < ApplicationRecord
  belongs_to :collection, counter_cache: :item_count
  belongs_to :account, optional: true

  enum :state,
       { pending: 0, accepted: 1, rejected: 2, revoked: 3 },
       validate: true

  alias reject! rejected!
  alias revoke! revoked!

  delegate :local?, :remote?, to: :collection

  validates :account_id, uniqueness: { scope: :collection_id, allow_nil: true }
  validates :position, numericality: { only_integer: true, greater_than: 0 }
  validates :approval_uri, presence: true, unless: -> { local? || account&.local? || !accepted? }
  validates :account, presence: true, if: :accepted?
  validates :object_uri, presence: true, if: -> { account.nil? }
  validates :uri, presence: true, if: :remote_item_with_remote_account?

  before_validation :set_position, on: :create

  scope :ordered, -> { order(position: :asc) }
  scope :with_accounts, -> { includes(account: :account_stat) }
  scope :not_blocked_by, ->(account) { joins(:account).where.not(account_id: account.block_relationships.select(:target_account_id)) }
  scope :local, -> { joins(:collection).merge(Collection.local) }
  scope :accepted_partial, ->(account) { joins(:account).merge(Account.local).accepted.where(uri: nil, account_id: account.id) }
  scope :pending_or_accepted, -> { where(state: [:pending, :accepted]) }

  def with_local_account?
    account&.local?
  end

  def remote_item_with_remote_account?
    remote? && account.present? && !account.local?
  end

  def object_type
    :featured_item
  end

  # Activities about the consent of local accounts are signed, so that they
  # can be forwarded
  def sign?
    true
  end

  private

  def set_position
    return if position.present? && position_changed?

    self.position = self.class.where(collection_id:).maximum(:position).to_i + 1
  end
end
