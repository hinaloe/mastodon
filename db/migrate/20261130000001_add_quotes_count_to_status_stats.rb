# frozen_string_literal: true

class AddQuotesCountToStatusStats < ActiveRecord::Migration[8.1]
  def change
    add_column :status_stats, :quotes_count, :bigint, null: false, default: 0
  end
end
