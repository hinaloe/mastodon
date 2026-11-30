# frozen_string_literal: true

# Quote ids appear in the URIs of quote authorizations, so make them as hard
# to enumerate as the ids of posts, as upstream does
class QuoteIdsToTimestampIds < ActiveRecord::Migration[8.1]
  def up
    safety_assured do
      execute("ALTER TABLE quotes ALTER COLUMN id SET DEFAULT timestamp_id('quotes')")
    end

    # Make sure we have a sequence to use.
    Mastodon::Snowflake.ensure_id_sequences_exist
  end

  def down
    safety_assured do
      execute('LOCK quotes')
      execute("SELECT setval('quotes_id_seq', (SELECT MAX(id) FROM quotes))")
      execute("ALTER TABLE quotes ALTER COLUMN id SET DEFAULT nextval('quotes_id_seq')")
    end
  end
end
