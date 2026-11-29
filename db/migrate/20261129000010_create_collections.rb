# frozen_string_literal: true

# Collections of accounts (FEP-7aa9), as in Mastodon 5.0. Only remote
# collections are stored for now.
class CreateCollections < ActiveRecord::Migration[8.1]
  def change
    create_table :collections do |t|
      t.belongs_to :account, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false
      t.text :description
      t.text :description_html
      t.string :uri, index: { unique: true, where: 'uri IS NOT NULL' }
      t.string :url
      t.string :language
      t.boolean :local, null: false # rubocop:disable Rails/ThreeStateBooleanColumn
      t.boolean :sensitive, null: false # rubocop:disable Rails/ThreeStateBooleanColumn
      t.boolean :discoverable, null: false # rubocop:disable Rails/ThreeStateBooleanColumn
      t.belongs_to :tag, foreign_key: { on_delete: :nullify }
      t.integer :original_number_of_items
      t.integer :item_count, null: false, default: 0

      t.timestamps
    end
  end
end
