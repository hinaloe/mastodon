# frozen_string_literal: true

# A `QuoteRequest` (FEP-044f), only serialized as the object of the `Accept`
# or `Reject` replying to a request received from another server
class ActivityPub::QuoteRequestSerializer < ActivityPub::Serializer
  context_extensions :quote_requests

  attributes :id, :type, :actor, :instrument
  attribute :virtual_object, key: :object

  # The id of the request being answered, which may not have been recorded,
  # e.g. when it is a duplicate of a request already answered
  def id
    instance_options[:activity_uri] || object.activity_uri
  end

  def type
    'QuoteRequest'
  end

  def actor
    ActivityPub::TagManager.instance.uri_for(object.account)
  end

  def virtual_object
    ActivityPub::TagManager.instance.uri_for(object.quoted_status)
  end

  def instrument
    ActivityPub::TagManager.instance.uri_for(object.status)
  end
end
