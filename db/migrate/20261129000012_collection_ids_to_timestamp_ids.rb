# frozen_string_literal: true

# The ids of collection items appear in the URIs of feature authorizations,
# so make them as hard to enumerate as the ids of posts, as upstream does
class CollectionIdsToTimestampIds < ActiveRecord::Migration[8.1]
  def up
    safety_assured do
      execute("ALTER TABLE collections ALTER COLUMN id SET DEFAULT timestamp_id('collections')")
      execute("ALTER TABLE collection_items ALTER COLUMN id SET DEFAULT timestamp_id('collection_items')")
    end

    # Make sure we have a sequence to use.
    Mastodon::Snowflake.ensure_id_sequences_exist
  end

  def down
    safety_assured do
      execute('LOCK collections')
      execute("SELECT setval('collections_id_seq', (SELECT MAX(id) FROM collections))")
      execute("ALTER TABLE collections ALTER COLUMN id SET DEFAULT nextval('collections_id_seq')")

      execute('LOCK collection_items')
      execute("SELECT setval('collection_items_id_seq', (SELECT MAX(id) FROM collection_items))")
      execute("ALTER TABLE collection_items ALTER COLUMN id SET DEFAULT nextval('collection_items_id_seq')")
    end
  end
end
