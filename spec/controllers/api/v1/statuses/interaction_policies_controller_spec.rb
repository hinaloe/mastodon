# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Api::V1::Statuses::InteractionPoliciesController do
  render_views

  let(:user)  { Fabricate(:user) }
  let(:token) { Fabricate(:accessible_access_token, resource_owner_id: user.id, scopes: 'write:statuses') }
  let(:status) { Fabricate(:status, account: user.account, quote_approval_policy: 0) }

  before do
    allow(controller).to receive(:doorkeeper_token) { token }
    allow(DistributionWorker).to receive(:perform_async)
    allow(ActivityPub::StatusUpdateDistributionWorker).to receive(:perform_async)
  end

  describe 'PUT #update' do
    it 'changes the quote policy and distributes the post without notifying anyone' do
      expect { put :update, params: { status_id: status.id, quote_approval_policy: 'followers' } }
        .to change { status.reload.quote_approval_policy }.to(InteractionPolicy::POLICY_FLAGS[:followers] << 16)
        .and(not_change { status.reload.edited_at })

      expect(response).to have_http_status(200)
      expect(body_as_json[:quote_approval]).to include(automatic: ['followers'])
      expect(DistributionWorker).to have_received(:perform_async).with(status.id, { 'update' => true, 'skip_notifications' => true })
      expect(ActivityPub::StatusUpdateDistributionWorker).to have_received(:perform_async).with(status.id, { 'updated_at' => be_a(String) })
    end

    it 'does not distribute the post when the policy does not change' do
      put :update, params: { status_id: status.id, quote_approval_policy: 'nobody' }

      expect(response).to have_http_status(200)
      expect(DistributionWorker).to_not have_received(:perform_async)
    end

    it 'refuses an unknown policy' do
      put :update, params: { status_id: status.id, quote_approval_policy: 'everyone' }

      expect(response).to have_http_status(422)
    end

    it 'does not change the policy of posts of others' do
      other_status = Fabricate(:status, quote_approval_policy: 0)

      put :update, params: { status_id: other_status.id, quote_approval_policy: 'public' }

      expect(response).to have_http_status(404)
      expect(other_status.reload.quote_approval_policy).to eq 0
    end

    it 'does not change the policy of boosts' do
      reblog = Fabricate(:status, account: user.account, reblog: Fabricate(:status))

      put :update, params: { status_id: reblog.id, quote_approval_policy: 'public' }

      expect(response).to have_http_status(404)
      expect(reblog.reload.quote_approval_policy).to eq 0
    end

    it 'keeps followers-only posts unquotable by others' do
      private_status = Fabricate(:status, account: user.account, visibility: :private)

      put :update, params: { status_id: private_status.id, quote_approval_policy: 'public' }

      expect(response).to have_http_status(200)
      expect(private_status.reload.quote_approval_policy).to eq 0
    end
  end
end
