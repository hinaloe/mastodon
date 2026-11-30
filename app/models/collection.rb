# frozen_string_literal: true

# == Schema Information
#
# Table name: collections
#
#  id                       :bigint(8)        not null, primary key
#  account_id               :bigint(8)        not null
#  name                     :string           not null
#  description              :text
#  description_html         :text
#  uri                      :string
#  url                      :string
#  language                 :string
#  local                    :boolean          not null
#  sensitive                :boolean          not null
#  discoverable             :boolean          not null
#  tag_id                   :bigint(8)
#  original_number_of_items :integer
#  item_count               :integer          default(0), not null
#  created_at               :datetime         not null
#  updated_at               :datetime         not null
#

# A collection of accounts recommended by its author (FEP-7aa9), as in
# Mastodon 5.0. Unlike upstream, local users cannot author collections yet,
# so only remote collections are stored, received from their servers.
class Collection < ApplicationRecord
  MAX_ITEMS = 25
  NAME_LENGTH_HARD_LIMIT = 256
  DESCRIPTION_LENGTH_HARD_LIMIT = 2048

  belongs_to :account
  belongs_to :tag, optional: true

  has_many :collection_items, dependent: :delete_all
  has_many :accepted_collection_items, -> { accepted }, class_name: 'CollectionItem', inverse_of: :collection # rubocop:disable Rails/HasManyOrHasOneDependent
  has_many :accounts, -> { merge(CollectionItem.pending_or_accepted) }, through: :collection_items

  validates :name, presence: true
  validates :name, length: { maximum: NAME_LENGTH_HARD_LIMIT }
  validates :description_html, length: { maximum: DESCRIPTION_LENGTH_HARD_LIMIT }, if: :remote?
  validates :local, inclusion: [true, false]
  validates :sensitive, inclusion: [true, false]
  validates :discoverable, inclusion: [true, false]
  validates :uri, presence: true, if: :remote?
  validates :original_number_of_items,
            presence: true,
            numericality: { greater_than_or_equal_to: 0 },
            if: :remote?

  scope :with_items, -> { includes(:collection_items).merge(CollectionItem.with_accounts) }
  scope :with_tag, -> { includes(:tag) }
  scope :discoverable, -> { where(discoverable: true) }
  scope :local, -> { where(local: true) }

  # Loads the items shown to `account` (see `#items_for`) for several
  # collections with a single query, to avoid one per collection
  def self.preload_items_for(collections, account = nil)
    collections = collections.to_a
    return collections if collections.empty?

    items = CollectionItem.where(collection_id: collections.map(&:id)).pending_or_accepted.ordered
    items = items.not_blocked_by(account) unless account.nil?
    items_by_collection = items.group_by(&:collection_id)

    collections.each do |collection|
      collection_items = items_by_collection.fetch(collection.id, [])
      collection_items = collection_items.select(&:accepted?) unless account&.id == collection.account_id
      collection.preloaded_items_for(account, collection_items)
    end
  end

  def remote?
    !local?
  end

  # The items shown to `account`: accepted ones, without the accounts they
  # block, and also pending ones for the author of the collection
  def items_for(account = nil, include_accounts: false)
    @items_for ||= {}
    @items_for[[account&.id, include_accounts]] ||= begin
      result = collection_items.ordered
      result = result.with_accounts if include_accounts
      result = account&.id == account_id ? result.pending_or_accepted : result.accepted
      result = result.not_blocked_by(account) unless account.nil?
      result
    end
  end

  # Used by `.preload_items_for`
  def preloaded_items_for(account, items)
    @items_for ||= {}
    @items_for[[account&.id, false]] = items
  end

  def tag_name
    tag&.name
  end

  def tag_name=(new_name)
    self.tag = new_name.present? ? Tag.find_or_create_by_names(new_name).first : nil
  end

  def object_type
    :featured_collection
  end
end
