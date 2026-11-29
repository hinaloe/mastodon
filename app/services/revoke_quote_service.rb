# frozen_string_literal: true

# Revokes the approval of a quote of a local post, and tells the servers who
# may know the quoting post by deleting its `QuoteAuthorization`
class RevokeQuoteService < BaseService
  include Payloadable

  def call(quote)
    @quote = quote
    @account = quote.quoted_account

    @quote.reject!
    distribute_update!
    distribute_stamp_deletion!
  end

  private

  def distribute_update!
    # There is nothing to update when the quoting post is being deleted
    return if @quote.status_id.nil? || @quote.status&.discarded?

    DistributionWorker.perform_async(@quote.status_id, { 'update' => true })
  end

  def distribute_stamp_deletion!
    # It is possible the quoted status has been soft-deleted.
    # In this case, `signed_activity_json` would fail, but we can just ignore
    # that, as we have already federated deletion.
    return if @quote.quoted_status.nil?

    ActivityPub::DeliveryWorker.push_bulk(inboxes) do |inbox_url|
      [signed_activity_json, @account.id, inbox_url]
    end
  end

  def inboxes
    # Unlike upstream, do not tell the audience of the quoted post about a
    # quoting post which is neither public nor unlisted
    statuses = [@quote.status]
    statuses << @quote.quoted_status if @quote.status.nil? || @quote.status.distributable?

    inboxes = statuses.compact.flat_map { |status| StatusReachFinder.new(status, unsafe: true).inboxes }

    # The reach of a remote quoting post does not include its own author, and
    # its followers are generally not known here, so always tell the server of
    # the quoting post, which would otherwise keep showing the quote
    inboxes.concat(Account.where(id: @quote.account_id).inboxes)
    inboxes.uniq
  end

  def signed_activity_json
    @signed_activity_json ||= Oj.dump(serialize_payload(@quote, ActivityPub::DeleteQuoteAuthorizationSerializer, signer: @account, always_sign: true, force_approval_id: true))
  end
end
