# frozen_string_literal: true

# Counts the quotes accepted before `quotes_count` existed
class BackfillStatusStatsQuotesCount < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def up
    safety_assured do
      execute <<~SQL.squish
        INSERT INTO status_stats (status_id, quotes_count, created_at, updated_at)
        SELECT quoted_status_id, COUNT(*), NOW(), NOW()
        FROM quotes
        WHERE state = 1 AND quoted_status_id IS NOT NULL
        GROUP BY quoted_status_id
        ON CONFLICT (status_id) DO UPDATE SET quotes_count = EXCLUDED.quotes_count, updated_at = NOW()
      SQL
    end
  end

  def down; end
end
