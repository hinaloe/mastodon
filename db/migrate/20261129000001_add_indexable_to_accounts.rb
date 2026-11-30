# frozen_string_literal: true

class AddIndexableToAccounts < ActiveRecord::Migration[8.1]
  def change
    add_column :accounts, :indexable, :boolean, default: false, null: false
  end
end
