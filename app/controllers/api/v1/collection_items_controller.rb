# frozen_string_literal: true

# Lets local accounts revoke their inclusion in a collection (FEP-7aa9), as in
# Mastodon 5.0. Local users cannot author collections yet, so adding and
# removing items is not supported.
class Api::V1::CollectionItemsController < Api::BaseController
  include Authorization

  before_action -> { doorkeeper_authorize! :write, :'write:collections' }
  before_action :require_user!
  before_action :set_collection
  before_action :set_collection_item

  def revoke
    authorize @collection_item, :revoke?

    RevokeCollectionItemService.new.call(@collection_item) if @collection_item.accepted?

    render_empty
  end

  private

  def set_collection
    @collection = Collection.find(params[:collection_id])
  end

  def set_collection_item
    @collection_item = @collection.collection_items.find(params[:id])
  end
end
