# frozen_string_literal: true

class ActivityPub::RejectQuoteRequestSerializer < ActivityPub::Serializer
  attributes :id, :type, :actor

  has_one :object, serializer: ActivityPub::QuoteRequestSerializer

  def id
    # Requests refused without a copy of the quoting post have no record, so
    # unlike upstream, give them a unique identifier anyway
    [ActivityPub::TagManager.instance.uri_for(object.quoted_account), '#rejects/quote_requests/', object.id || SecureRandom.uuid].join
  end

  def type
    'Reject'
  end

  def actor
    ActivityPub::TagManager.instance.uri_for(object.quoted_account)
  end
end
