# frozen_string_literal: true

# Asks the author of a remote post to approve a local post quoting it
# (FEP-044f). The answer is handled by `ActivityPub::Activity::Accept` or
# `ActivityPub::Activity::Reject`.
class ActivityPub::QuoteRequestWorker < ActivityPub::RawDistributionWorker
  def perform(quote_id)
    @quote = Quote.find(quote_id)
    @account = @quote.account

    # The request may have been answered, or the quoting post deleted, by now
    return unless @quote.pending? && @quote.status.present?

    distribute!
  rescue ActiveRecord::RecordNotFound
    true
  end

  protected

  def inboxes
    @inboxes ||= [@quote.quoted_account&.inbox_url].compact_blank
  end

  def payload
    @payload ||= Oj.dump(serialize_payload(@quote, ActivityPub::QuoteRequestSerializer, signer: @account, allow_post_inlining: true))
  end
end
