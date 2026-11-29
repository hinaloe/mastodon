# frozen_string_literal: true

# Revocations by local accounts of their inclusion in remote collections
# (FEP-7aa9), keyed by the URI of the collection so that they outlive the
# items and collections the author of the collection removes
class CreateCollectionItemRevocations < ActiveRecord::Migration[8.1]
  def up
    create_table :collection_item_revocations do |t|
      t.belongs_to :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :collection_uri, null: false

      t.timestamps
    end

    add_index :collection_item_revocations, [:account_id, :collection_uri], unique: true, name: 'index_collection_item_revocations_on_account_and_uri'

    # Copy the revocations recorded so far; this only reads the new and
    # small collection tables
    safety_assured do
      execute <<~SQL.squish
        INSERT INTO collection_item_revocations (account_id, collection_uri, created_at, updated_at)
        SELECT collection_items.account_id, collections.uri, collection_items.updated_at, collection_items.updated_at
        FROM collection_items
        INNER JOIN collections ON collections.id = collection_items.collection_id
        INNER JOIN accounts ON accounts.id = collection_items.account_id
        WHERE collection_items.state = 3 AND accounts.domain IS NULL AND collections.uri IS NOT NULL
        ON CONFLICT DO NOTHING
      SQL
    end
  end

  def down
    drop_table :collection_item_revocations
  end
end
