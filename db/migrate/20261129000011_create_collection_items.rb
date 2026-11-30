# frozen_string_literal: true

# Accounts featured in collections (FEP-7aa9), as in Mastodon 5.0, along with
# the consent local accounts gave to remote collections
class CreateCollectionItems < ActiveRecord::Migration[8.1]
  def change
    create_table :collection_items do |t|
      t.belongs_to :collection, null: false, foreign_key: { on_delete: :cascade }
      t.belongs_to :account, foreign_key: { on_delete: :cascade }, index: false
      t.integer :position, null: false, default: 1
      t.string :object_uri
      t.string :approval_uri, index: { unique: true, where: 'approval_uri IS NOT NULL' }
      t.string :activity_uri
      t.string :uri, index: { unique: true, where: 'uri IS NOT NULL' }
      t.datetime :approval_last_verified_at
      t.integer :state, null: false, default: 0

      t.timestamps
    end

    add_index :collection_items, [:account_id, :collection_id], unique: true
    add_index :collection_items, :state, where: 'state IN (2, 3)'
  end
end
