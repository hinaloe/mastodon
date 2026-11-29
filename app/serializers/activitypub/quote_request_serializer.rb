# frozen_string_literal: true

# A `QuoteRequest` (FEP-044f), sent by `ActivityPub::QuoteRequestWorker` for
# local posts quoting remote ones, or serialized as the object of the `Accept`
# or `Reject` replying to a request received from another server
class ActivityPub::QuoteRequestSerializer < ActivityPub::Serializer
  def self.serializer_for(model, options)
    case model.class.name
    when 'Status'
      ActivityPub::NoteSerializer
    else
      super
    end
  end

  context_extensions :quote_requests

  attributes :id, :type, :actor
  attribute :virtual_object, key: :object

  has_one :instrument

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

  # Requests sent from here inline the quoting post, so that the quoted
  # server does not have to fetch it
  def instrument
    instance_options[:allow_post_inlining] && object.status.local? ? object.status : ActivityPub::TagManager.instance.uri_for(object.status)
  end
end
