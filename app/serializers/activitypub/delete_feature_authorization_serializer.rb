# frozen_string_literal: true

class ActivityPub::DeleteFeatureAuthorizationSerializer < ActivityPub::Serializer
  attributes :id, :type, :actor, :to

  has_one :virtual_object, key: :object, serializer: ActivityPub::FeatureAuthorizationSerializer

  def id
    [ActivityPub::TagManager.instance.feature_authorization_uri_for(object), '#delete'].join
  end

  def virtual_object
    object
  end

  def type
    'Delete'
  end

  def actor
    ActivityPub::TagManager.instance.uri_for(object.account)
  end

  def to
    [ActivityPub::TagManager::COLLECTIONS[:public]]
  end
end
