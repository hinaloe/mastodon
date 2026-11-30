# frozen_string_literal: true

# Lists the accepted quotes of a post, and lets its author revoke them
class Api::V1::Statuses::QuotesController < Api::BaseController
  include Authorization

  before_action -> { doorkeeper_authorize! :read, :'read:statuses' }, only: :index
  before_action -> { doorkeeper_authorize! :write, :'write:statuses' }, only: :revoke
  before_action :require_user!, only: :revoke
  before_action :set_status
  before_action :set_quote, only: :revoke
  after_action :insert_pagination_headers, only: :index

  def index
    @statuses = load_statuses
    render json: @statuses, each_serializer: REST::StatusSerializer, relationships: StatusRelationshipsPresenter.new(@statuses, current_user&.account_id)
  end

  def revoke
    authorize @quote, :revoke?

    RevokeQuoteService.new.call(@quote)

    # Unlike upstream, do not expose a quoting post the author of the quoted
    # post may not see (which should not happen, as accepting a quote gives
    # them access to it); respond with an empty object instead
    # The quoting post is not loaded either when it has been soft-deleted
    if @quote.status.present? && StatusPolicy.new(current_account, @quote.status).show?
      render json: @quote.status, serializer: REST::StatusSerializer
    else
      render json: {}
    end
  end

  private

  def set_status
    @status = Status.find(params[:status_id])
    authorize @status, :show?
  rescue ActiveRecord::RecordNotFound, Mastodon::NotPermittedError
    not_found
  end

  # The quote is designated by the id of the quoting post, as upstream does.
  # Unlike upstream, which also rejects pending quotes this way, only
  # accepted quotes can be revoked.
  def set_quote
    @quote = @status.quotes.accepted.find_by!(status_id: params[:id])
  end

  def load_statuses
    quotes = visible_quotes.paginate_by_max_id(limit_param(DEFAULT_STATUSES_LIMIT), params[:max_id], params[:since_id]).to_a

    # Store next page info before filtering
    @records_continue    = quotes.size == limit_param(DEFAULT_STATUSES_LIMIT)
    @pagination_since_id = quotes.first&.id
    @pagination_max_id   = quotes.last&.id if @records_continue

    statuses_by_id = cache_collection(Status.where(id: quotes.map(&:status_id)), Status).index_by(&:id)
    statuses = quotes.filter_map { |quote| statuses_by_id[quote.status_id] }

    # The author of the quoted post can see all quotes of it, as they have
    # been given access to them. Unlike upstream, others are explicitly
    # checked for access to each quoting post.
    unless quoted_status_author?
      relations = relations_map(statuses)
      statuses.select! { |status| StatusPolicy.new(current_account, status, relations).show? }
      statuses.reject! { |status| StatusFilter.new(status, current_account, relations).filtered? }
    end

    statuses
  end

  # Unlike upstream, only list quoting posts which are public or unlisted to
  # others than the author of the quoted post, and filter them before
  # paginating, so that the pagination does not reveal the ids of quotes of
  # other posts, which could be used to fetch their `QuoteAuthorization`
  def visible_quotes
    scope = @status.quotes.accepted
    return scope if quoted_status_author?

    scope.joins(:status).where(statuses: { visibility: Status.visibilities.values_at('public', 'unlisted') })
  end

  def quoted_status_author?
    current_account.present? && current_account.id == @status.account_id
  end

  # This fork has no `Account#preload_relations!`, so load the relations of
  # the viewer with the authors of the quoting posts at once, as
  # `StatusThreadingConcern` does, to avoid querying them for each post
  def relations_map(statuses)
    return {} if current_account.nil?

    account_ids = statuses.map(&:account_id).uniq
    domains     = statuses.filter_map(&:account_domain).uniq

    {
      blocking: Account.blocking_map(account_ids, current_account.id),
      blocked_by: Account.blocked_by_map(account_ids, current_account.id),
      muting: Account.muting_map(account_ids, current_account.id),
      following: Account.following_map(account_ids, current_account.id),
      domain_blocking_by_domain: Account.domain_blocking_map_by_domain(domains, current_account.id),
    }
  end

  def insert_pagination_headers
    set_pagination_headers(next_path, prev_path)
  end

  def next_path
    api_v1_status_quotes_url pagination_params(max_id: @pagination_max_id) if @records_continue
  end

  def prev_path
    api_v1_status_quotes_url pagination_params(since_id: @pagination_since_id) unless @pagination_since_id.nil?
  end

  def pagination_params(core_params)
    params.slice(:limit).permit(:limit).merge(core_params)
  end
end
