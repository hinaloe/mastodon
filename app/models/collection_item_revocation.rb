# frozen_string_literal: true

# == Schema Information
#
# Table name: collection_item_revocations
#
#  id             :bigint(8)        not null, primary key
#  account_id     :bigint(8)        not null
#  collection_uri :string           not null
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#

# A local account revoked its inclusion in a remote collection (FEP-7aa9).
# This fork-specific record is keyed by the URI of the collection rather than
# by its item, so that the revocation outlives anything the author of the
# collection does, such as removing the item or the whole collection, and a
# later `FeatureRequest` for the same collection is still refused.
class CollectionItemRevocation < ApplicationRecord
  belongs_to :account

  validates :collection_uri, presence: true

  def self.revoked?(account, collection_uri)
    return false if account.nil? || collection_uri.blank?

    exists?(account: account, collection_uri: collection_uri)
  end
end
