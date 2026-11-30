# frozen_string_literal: true

# The collections (FEP-7aa9) featuring the current account, as in Mastodon 5.0
class Api::V1::InCollectionsController < Api::BaseController
  include Authorization

  DEFAULT_COLLECTIONS_LIMIT = 40

  before_action -> { doorkeeper_authorize! :read, :'read:collections' }
  before_action :require_user!
  before_action :set_account
  before_action :set_collections

  after_action :insert_pagination_headers

  def index
    authorize @account, :index_featured_in_collections?
    Collection.preload_items_for(@collections, current_account)

    render json: @collections, each_serializer: REST::CollectionSerializer, adapter: :json
  end

  private

  def set_account
    @account = Account.find(params[:account_id])
  end

  def set_collections
    # Unlike upstream, leave out the collections of suspended accounts
    @collections = @account.featured_in_collections
                           .joins(:account)
                           .merge(Account.without_suspended)
                           .with_tag
                           .order(id: :desc)
                           .offset(offset_param)
                           .limit(collections_limit_param)
  end

  def insert_pagination_headers
    set_pagination_headers(next_path, prev_path)
  end

  def next_path
    return unless records_continue?

    api_v1_account_in_collections_url(@account, pagination_params(offset: offset_param + collections_limit_param))
  end

  def prev_path
    return if offset_param.zero?

    api_v1_account_in_collections_url(@account, pagination_params(offset: [offset_param - collections_limit_param, 0].max))
  end

  def records_continue?
    @collections.size == collections_limit_param
  end

  def offset_param
    [params[:offset].to_i, 0].max
  end

  def collections_limit_param
    [limit_param(DEFAULT_COLLECTIONS_LIMIT), 1].max
  end

  def pagination_params(core_params)
    params.slice(:limit).permit(:limit).merge(core_params)
  end
end
