# frozen_string_literal: true

class ActivityPub::AcceptFeatureRequestSerializer < ActivityPub::Serializer
  attributes :id, :type, :actor, :to, :result

  attribute :virtual_object, key: :object

  def id
    [ActivityPub::TagManager.instance.uri_for(object.account), '#accepts/feature_requests/', object.id].join
  end

  def type
    'Accept'
  end

  def actor
    ActivityPub::TagManager.instance.uri_for(object.account)
  end

  def to
    ActivityPub::TagManager.instance.uri_for(object.collection.account)
  end

  # The id of the request being answered, which may not be the one recorded,
  # e.g. when the request is repeated
  def virtual_object
    instance_options[:activity_uri] || object.activity_uri
  end

  def result
    ActivityPub::TagManager.instance.feature_authorization_uri_for(object)
  end
end
