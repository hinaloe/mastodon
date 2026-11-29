# frozen_string_literal: true

# Changes who can quote a post without editing it, as upstream does
class Api::V1::Statuses::InteractionPoliciesController < Api::BaseController
  include Authorization

  before_action -> { doorkeeper_authorize! :write, :'write:statuses' }
  before_action :require_user!
  before_action :set_status

  def update
    authorize @status, :update?

    @status.update!(quote_approval_policy: quote_approval_policy)

    broadcast_updates! if @status.quote_approval_policy_previously_changed?

    render json: @status, serializer: REST::StatusSerializer
  end

  private

  def set_status
    @status = Status.where(account: current_account, reblog_of_id: nil).find(params[:status_id])
  end

  def quote_approval_policy
    Status.quote_approval_policy_for(params[:quote_approval_policy].presence || current_user.setting_default_quote_policy || 'public')
  rescue ArgumentError
    raise Mastodon::ValidationError, "Unknown quote policy: #{params[:quote_approval_policy]}"
  end

  # The content did not change, so neither boosters nor quoters are notified
  def broadcast_updates!
    DistributionWorker.perform_async(@status.id, { 'update' => true, 'skip_notifications' => true })
    ActivityPub::StatusUpdateDistributionWorker.perform_async(@status.id, { 'updated_at' => Time.now.utc.iso8601 })
  end
end
