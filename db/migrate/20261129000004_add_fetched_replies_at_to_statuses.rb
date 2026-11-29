# frozen_string_literal: true

class AddFetchedRepliesAtToStatuses < ActiveRecord::Migration[8.1]
  def change
    add_column :statuses, :fetched_replies_at, :datetime, null: true
  end
end
