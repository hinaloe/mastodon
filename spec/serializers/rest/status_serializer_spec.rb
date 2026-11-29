# frozen_string_literal: true

require 'rails_helper'

RSpec.describe REST::StatusSerializer do
  subject do
    JSON.parse(ActiveModelSerializers::SerializableResource.new(status, serializer: described_class, scope: current_user, scope_name: :current_user).to_json).deep_symbolize_keys
  end

  let(:current_user) { Fabricate(:user) }
  let(:status) { Fabricate(:status) }

  context 'without a quote' do
    it 'has no quote' do
      expect(subject[:quote]).to be_nil
    end
  end

  context 'with a pending FEP-044f quote' do
    before { Fabricate(:quote, status: status, state: :pending) }

    it 'exposes the state but not the quoted post' do
      expect(subject[:quote]).to eq(state: 'pending', quoted_status: nil)
    end
  end

  context 'with a pending legacy quote' do
    before { Fabricate(:quote, status: status, state: :pending, legacy: true) }

    it 'does not expose the quote' do
      expect(subject[:quote]).to be_nil
    end
  end

  context 'with an accepted quote and preloaded relationships' do
    subject do
      JSON.parse(ActiveModelSerializers::SerializableResource.new(status, serializer: described_class, scope: current_user, scope_name: :current_user, relationships: relationships).to_json).deep_symbolize_keys
    end

    let(:quoted_status) { Fabricate(:status) }
    let(:relationships) { StatusRelationshipsPresenter.new([status.reload], current_user.account_id) }

    before do
      Fabricate(:quote, status: status, quoted_status: quoted_status, state: :accepted)
    end

    it 'exposes the quoted post' do
      expect(subject[:quote]).to include(state: 'accepted', quoted_status: include(id: quoted_status.id.to_s))
    end

    it 'filters the quoted post once, using the preloaded relations' do
      allow(StatusFilter).to receive(:new).and_call_original

      subject

      expect(StatusFilter).to have_received(:new).with(quoted_status, current_user.account, include(:blocking, :blocked_by, :muting, :following, :domain_blocking_by_domain)).once
    end

    context 'when the viewer mutes the author of the quoted post' do
      before { current_user.account.mute!(quoted_status.account) }

      it 'exposes the quoted post as muted' do
        expect(subject[:quote]).to include(state: 'muted_account', quoted_status: include(id: quoted_status.id.to_s))
      end
    end

    context 'when the author of the quoted post blocks the viewer' do
      before { quoted_status.account.block!(current_user.account) }

      it 'does not expose the quoted post' do
        expect(subject[:quote]).to include(state: 'unauthorized', quoted_status: nil)
      end
    end
  end

  context 'with an accepted quote of a post which itself quotes a post' do
    let(:quoted_status) { Fabricate(:status) }

    before do
      Fabricate(:quote, status: quoted_status, state: :accepted)
      Fabricate(:quote, status: status, quoted_status: quoted_status, state: :accepted)
    end

    it 'only references the nested quoted post by its id' do
      expect(subject[:quote][:quoted_status]).to include(id: quoted_status.id.to_s)
      expect(subject[:quote][:quoted_status][:quote]).to include(state: 'accepted', quoted_status_id: quoted_status.quote.quoted_status_id.to_s)
      expect(subject[:quote][:quoted_status][:quote]).to_not have_key(:quoted_status)
    end
  end

  describe 'quotes_count' do
    it 'counts the accepted quotes of the post' do
      Fabricate(:quote, quoted_status: status, state: :accepted)
      Fabricate(:quote, quoted_status: status, state: :pending)

      expect(subject[:quotes_count]).to eq 1
    end
  end

  describe 'quote_approval' do
    let(:author) { Fabricate(:account) }
    let(:status) { Fabricate(:status, account: author, quote_approval_policy: policy) }

    context 'when anyone can quote the post' do
      let(:policy) { InteractionPolicy::POLICY_FLAGS[:public] << 16 }

      it 'lets the viewer quote it automatically' do
        expect(subject[:quote_approval]).to eq(automatic: ['public'], manual: [], current_user: 'automatic')
      end
    end

    context 'when only followers can quote the post' do
      let(:policy) { InteractionPolicy::POLICY_FLAGS[:followers] << 16 }

      it 'does not let a viewer who does not follow the author quote it' do
        expect(subject[:quote_approval]).to eq(automatic: ['followers'], manual: [], current_user: 'denied')
      end

      it 'lets a follower quote it automatically' do
        current_user.account.follow!(author)

        expect(subject[:quote_approval]).to include(current_user: 'automatic')
      end
    end

    context 'when nobody can quote the post' do
      let(:policy) { 0 }

      it 'does not let the viewer quote it' do
        expect(subject[:quote_approval]).to eq(automatic: [], manual: [], current_user: 'denied')
      end

      it 'lets its author quote it' do
        own_status = Fabricate(:status, account: current_user.account, quote_approval_policy: 0)
        json = JSON.parse(ActiveModelSerializers::SerializableResource.new(own_status, serializer: described_class, scope: current_user, scope_name: :current_user).to_json).deep_symbolize_keys

        expect(json[:quote_approval]).to include(current_user: 'automatic')
      end
    end

    context 'with a boost' do
      let(:policy) { InteractionPolicy::POLICY_FLAGS[:public] << 16 }
      let(:reblog) { Fabricate(:status, reblog: status) }

      it 'uses the policy of the boosted post' do
        json = JSON.parse(ActiveModelSerializers::SerializableResource.new(reblog, serializer: described_class, scope: current_user, scope_name: :current_user).to_json).deep_symbolize_keys

        expect(json[:quote_approval]).to eq(automatic: ['public'], manual: [], current_user: 'automatic')
      end
    end

    context 'without a viewer' do
      let(:current_user) { nil }
      let(:policy) { InteractionPolicy::POLICY_FLAGS[:public] << 16 }

      it 'does not know whether the viewer can quote it' do
        expect(subject[:quote_approval]).to eq(automatic: ['public'], manual: [], current_user: 'denied')
      end
    end
  end

  describe 'quote_approval of a remote post' do
    let(:remote_account) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/users/alice') }
    let(:status) { Fabricate(:status, account: remote_account, uri: 'https://example.com/statuses/1', quote_approval_policy: policy) }

    context 'when anyone can quote it automatically' do
      let(:policy) { InteractionPolicy::POLICY_FLAGS[:public] << 16 }

      it 'lets the viewer quote it' do
        expect(subject[:quote_approval]).to eq(automatic: ['public'], manual: [], current_user: 'automatic')
      end
    end

    context 'when anyone can quote it with manual approval' do
      let(:policy) { InteractionPolicy::POLICY_FLAGS[:public] }

      it 'lets the viewer ask to quote it' do
        expect(subject[:quote_approval]).to eq(automatic: [], manual: ['public'], current_user: 'manual')
      end
    end

    context 'when the accounts its author follows can quote it' do
      let(:policy) { InteractionPolicy::POLICY_FLAGS[:following] << 16 }

      it 'only lets them quote it' do
        expect(subject[:quote_approval]).to include(automatic: ['following'], current_user: 'denied')

        remote_account.follow!(current_user.account)
        json = JSON.parse(ActiveModelSerializers::SerializableResource.new(status.reload, serializer: described_class, scope: current_user, scope_name: :current_user).to_json).deep_symbolize_keys

        expect(json[:quote_approval]).to include(current_user: 'automatic')
      end
    end

    context 'when its policy is not supported' do
      let(:policy) { InteractionPolicy::POLICY_FLAGS[:unsupported_policy] << 16 }

      it 'does not know whether the viewer can quote it' do
        expect(subject[:quote_approval]).to include(automatic: ['unsupported_policy'], current_user: 'unknown')
      end
    end

    context 'without a policy' do
      let(:policy) { 0 }

      it 'does not let the viewer quote it' do
        expect(subject[:quote_approval]).to eq(automatic: [], manual: [], current_user: 'denied')
      end
    end
  end

  describe 'quote_approval with preloaded relationships' do
    subject do
      JSON.parse(ActiveModelSerializers::SerializableResource.new(statuses, each_serializer: described_class, scope: current_user, scope_name: :current_user, relationships: StatusRelationshipsPresenter.new(statuses, current_user.account_id)).to_json).map(&:deep_symbolize_keys)
    end

    let(:followed) { Fabricate(:account) }
    let(:follower) { Fabricate(:account) }
    let(:stranger) { Fabricate(:account) }
    let(:statuses) do
      [
        Fabricate(:status, account: followed, quote_approval_policy: InteractionPolicy::POLICY_FLAGS[:followers] << 16),
        Fabricate(:status, account: follower, quote_approval_policy: InteractionPolicy::POLICY_FLAGS[:following] << 16),
        Fabricate(:status, account: stranger, quote_approval_policy: (InteractionPolicy::POLICY_FLAGS[:followers] | InteractionPolicy::POLICY_FLAGS[:following]) << 16),
      ]
    end

    before do
      current_user.account.follow!(followed)
      follower.follow!(current_user.account)
    end

    it 'uses them instead of querying each relationship' do
      allow_any_instance_of(Account).to receive(:following?).and_raise('Unexpected query') # rubocop:disable RSpec/AnyInstance

      expect(subject.map { |json| json[:quote_approval][:current_user] }).to eq %w(automatic automatic denied)
    end
  end
end
