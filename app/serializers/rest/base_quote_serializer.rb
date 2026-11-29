# frozen_string_literal: true

class REST::BaseQuoteSerializer < ActiveModel::Serializer
  attributes :state

  def state
    return object.state unless object.accepted?

    # Extra states when a status is unavailable
    return 'deleted' if object.quoted_status.nil?

    filter_state || object.state
  end

  # The quoted post is only exposed once the quote has been approved, and if
  # the viewer is allowed to see it. Reblogs can never be quoted.
  def quoted_status
    object.quoted_status if (object.accepted? || instance_options[:source_requested]) && object.quoted_status.present? && !object.quoted_status&.reblog? && filter_state != 'unauthorized'
  end

  private

  # Evaluated once, as it takes several queries without preloaded relations
  def filter_state
    return @filter_state if defined?(@filter_state)

    @filter_state = StatusFilter.new(object.quoted_status, current_user&.account, preloaded_relations).filter_state_for_quote
  end

  def preloaded_relations
    return {} if current_user.nil? || !instance_options[:relationships].respond_to?(:quoted_status_relations)

    instance_options[:relationships].quoted_status_relations(object.quoted_status) || {}
  end
end
