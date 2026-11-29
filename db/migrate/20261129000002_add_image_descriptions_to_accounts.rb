# frozen_string_literal: true

class AddImageDescriptionsToAccounts < ActiveRecord::Migration[8.1]
  def change
    add_column :accounts, :avatar_description, :string, default: '', null: false
    add_column :accounts, :header_description, :string, default: '', null: false
  end
end
