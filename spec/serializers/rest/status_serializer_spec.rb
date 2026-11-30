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
end
