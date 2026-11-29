# frozen_string_literal: true

class ActivityPub::RejectFeatureRequestSerializer < ActivityPub::Serializer
  attributes :id, :type, :actor, :to

  attribute :virtual_object, key: :object

  def id
    # Refused requests have no record, so unlike upstream, give them a unique
    # identifier anyway
    [ActivityPub::TagManager.instance.uri_for(object.account), '#rejects/feature_requests/', object.id || SecureRandom.uuid].join
  end

  def type
    'Reject'
  end

  def actor
    ActivityPub::TagManager.instance.uri_for(object.account)
  end

  def to
    ActivityPub::TagManager.instance.uri_for(object.collection.account)
  end

  def virtual_object
    instance_options[:activity_uri] || object.activity_uri
  end
end
