# frozen_string_literal: true

Fabricator(:collection) do
  account      { Fabricate.build(:account) }
  name         { sequence(:name) { |i| "Collection ##{i}" } }
  description  'People to follow'
  local        true
  sensitive    false
  discoverable true
end

Fabricator(:remote_collection, from: :collection) do
  account do
    Fabricate.build(:account, domain: 'example.com').tap do |account|
      account.uri = "https://example.com/users/#{account.username}"
      account.inbox_url = "#{account.uri}/inbox"
    end
  end
  local false
  description nil
  description_html '<p>People to follow</p>'
  uri { sequence(:uri) { |i| "https://example.com/collections/#{i}" } }
  original_number_of_items 0
end
