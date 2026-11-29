# frozen_string_literal: true

# Revokes the inclusions of a local account in remote collections (FEP-7aa9)
# which its feature policy no longer allows, e.g. after the account restricted
# who can feature it
class RevokeDisallowedCollectionItemsWorker
  include Sidekiq::Worker

  sidekiq_options queue: 'pull', lock: :until_executed

  def perform(account_id)
    account = Account.find(account_id)
    return unless account.local?

    account.collection_items.accepted.includes(collection: :account).find_each do |collection_item|
      next if AccountPolicy.new(collection_item.collection.account, account).feature?

      RevokeCollectionItemService.new.call(collection_item)
    end
  rescue ActiveRecord::RecordNotFound
    true
  end
end
