# frozen_string_literal: true

class StatusRelationshipsPresenter
  attr_reader :reblogs_map, :favourites_map, :mutes_map, :pins_map,
              :bookmarks_map

  def initialize(statuses, current_account_id = nil, **options)
    if current_account_id.nil?
      @reblogs_map    = {}
      @favourites_map = {}
      @bookmarks_map  = {}
      @mutes_map      = {}
      @pins_map       = {}
    else
      statuses            = statuses.compact
      quoted_statuses     = statuses.filter_map { |s| s.proper.quote&.quoted_status }
      status_ids          = (statuses.flat_map { |s| [s.id, s.reblog_of_id] } + quoted_statuses.map(&:id)).uniq.compact
      conversation_ids    = (statuses + quoted_statuses).filter_map(&:conversation_id).uniq
      pinnable_status_ids = (statuses.map(&:proper) + quoted_statuses).filter_map { |s| s.id if s.account_id == current_account_id && %w(public unlisted private).include?(s.visibility) }

      @reblogs_map     = Status.reblogs_map(status_ids, current_account_id).merge(options[:reblogs_map] || {})
      @favourites_map  = Status.favourites_map(status_ids, current_account_id).merge(options[:favourites_map] || {})
      @bookmarks_map   = Status.bookmarks_map(status_ids, current_account_id).merge(options[:bookmarks_map] || {})
      @mutes_map       = Status.mutes_map(conversation_ids, current_account_id).merge(options[:mutes_map] || {})
      @pins_map        = Status.pins_map(pinnable_status_ids, current_account_id).merge(options[:pins_map] || {})

      @current_account_id = current_account_id
      @quoted_accounts    = quoted_statuses.map(&:account).uniq
      @author_ids         = (statuses.map { |s| s.proper.account_id } + quoted_statuses.map(&:account_id)).uniq
    end
  end

  # Whether the current account follows the author of a post, and the other
  # way around, to know whether it can quote the post, loaded at once for
  # all the authors. Returns nil for posts of other authors.
  def quote_policy_relations(status)
    return if @author_ids.blank? || @author_ids.exclude?(status.account_id)

    @quote_policy_relations ||= {
      following: Account.following_map(@author_ids, @current_account_id),
      followed_by: Account.followed_by_map(@author_ids, @current_account_id),
    }
  end

  # Relations of the current account with the author of a quoted post, for
  # `StatusFilter`, loaded at once for all the quoted posts. Returns nil for
  # posts whose author is not known here, for which the maps would be wrong.
  def quoted_status_relations(status)
    return if @quoted_accounts.blank? || @quoted_accounts.none? { |account| account.id == status.account_id }

    @quoted_status_relations ||= begin
      account_ids = @quoted_accounts.map(&:id)
      domains     = @quoted_accounts.filter_map(&:domain).uniq

      {
        blocking: Account.blocking_map(account_ids, @current_account_id),
        blocked_by: Account.blocked_by_map(account_ids, @current_account_id),
        muting: Account.muting_map(account_ids, @current_account_id),
        following: Account.following_map(account_ids, @current_account_id),
        domain_blocking_by_domain: Account.domain_blocking_map_by_domain(domains, @current_account_id),
      }
    end
  end
end
