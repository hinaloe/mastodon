# frozen_string_literal: true

# The following collection of remote accounts, needed to understand quote
# policies allowing the accounts they follow, as upstream stores it
class AddFollowingURLToAccounts < ActiveRecord::Migration[8.1]
  def change
    add_column :accounts, :following_url, :string, default: '', null: false
  end
end
