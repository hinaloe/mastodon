# frozen_string_literal: true

# The consent a local account gave to be featured in a remote collection
# (FEP-7aa9)
class ActivityPub::FeatureAuthorizationSerializer < ActivityPub::Serializer
  context_extensions :featured_collections, :quote_authorizations

  attributes :id, :type, :interacting_object, :interaction_target

  def id
    ActivityPub::TagManager.instance.feature_authorization_uri_for(object)
  end

  def type
    'FeatureAuthorization'
  end

  def interaction_target
    ActivityPub::TagManager.instance.uri_for(object.account)
  end

  def interacting_object
    ActivityPub::TagManager.instance.uri_for(object.collection)
  end
end
