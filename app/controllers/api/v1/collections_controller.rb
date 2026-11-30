# frozen_string_literal: true

# Read-only access to collections (FEP-7aa9), as in Mastodon 5.0. Local users
# cannot author collections yet, so only remote ones are listed.
class Api::V1::CollectionsController < Api::BaseController
  include Authorization

  DEFAULT_COLLECTIONS_LIMIT = 40

  before_action -> { authorize_if_got_token! :read, :'read:collections' }

  before_action :set_account, only: [:index]
  before_action :set_collections, only: [:index]
  before_action :set_collection, only: [:show]

  after_action :insert_pagination_headers, only: [:index]

  def index
    authorize @account, :index_collections?
    Collection.preload_items_for(@collections, current_account)

    render json: @collections, each_serializer: REST::CollectionSerializer, adapter: :json
  rescue Mastodon::NotPermittedError
    render json: { collections: [] }
  end

  def show
    authorize @collection, :show?

    render json: @collection, serializer: REST::CollectionWithAccountsSerializer
  end

  private

  def set_account
    @account = Account.find(params[:account_id])
  end

  def set_collections
    @collections = @account.suspended? ? Collection.none : @account.collections
    @collections = @collections
                   .with_tag
                   .order(created_at: :desc)
                   .offset(offset_param)
                   .limit(collections_limit_param)
    @collections = @collections.discoverable unless @account == current_account
  end

  def set_collection
    @collection = Collection.find(params[:id])
  end

  def insert_pagination_headers
    set_pagination_headers(next_path, prev_path)
  end

  def next_path
    return unless records_continue?

    api_v1_account_collections_url(@account, pagination_params(offset: offset_param + collections_limit_param))
  end

  def prev_path
    return if offset_param.zero?

    api_v1_account_collections_url(@account, pagination_params(offset: [offset_param - collections_limit_param, 0].max))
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
