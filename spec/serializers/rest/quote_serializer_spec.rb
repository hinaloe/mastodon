# frozen_string_literal: true

require 'rails_helper'

RSpec.describe REST::QuoteSerializer do
  subject do
    JSON.parse(ActiveModelSerializers::SerializableResource.new(quote, serializer: described_class, scope: current_user, scope_name: :current_user).to_json)
  end

  let(:current_user) { Fabricate(:user) }
  let(:quote) { Fabricate(:quote) }

  context 'with a pending quote' do
    it 'returns expected values' do
      expect(subject.deep_symbolize_keys)
        .to include(
          quoted_status: nil,
          state: 'pending'
        )
    end
  end

  context 'with an accepted quote' do
    let(:quote) { Fabricate(:quote, state: :accepted) }

    it 'returns expected values' do
      expect(subject.deep_symbolize_keys)
        .to include(
          quoted_status: include(id: quote.quoted_status_id.to_s),
          state: 'accepted'
        )
    end
  end

  context 'with an accepted quote of a deleted post' do
    let(:quote) { Fabricate(:quote, state: :accepted) }

    before do
      quote.quoted_status.destroy!
      quote.reload
    end

    it 'returns expected values' do
      expect(subject.deep_symbolize_keys)
        .to include(
          quoted_status: nil,
          state: 'deleted'
        )
    end
  end

  context 'with an accepted quote of a user who blocks the viewer' do
    let(:quote) { Fabricate(:quote, state: :accepted) }

    before do
      quote.quoted_account.block!(current_user.account)
    end

    it 'returns expected values' do
      expect(subject.deep_symbolize_keys)
        .to include(
          quoted_status: nil,
          state: 'unauthorized'
        )
    end
  end

  context 'with an accepted quote of a user the viewer blocks' do
    let(:quote) { Fabricate(:quote, state: :accepted) }

    before do
      current_user.account.block!(quote.quoted_account)
    end

    it 'returns expected values' do
      expect(subject.deep_symbolize_keys)
        .to include(
          quoted_status: include(id: quote.quoted_status_id.to_s),
          state: 'blocked_account'
        )
    end
  end

  context 'with an accepted quote of a user the viewer mutes' do
    let(:quote) { Fabricate(:quote, state: :accepted) }

    before do
      current_user.account.mute!(quote.quoted_account)
    end

    it 'returns expected values' do
      expect(subject.deep_symbolize_keys)
        .to include(state: 'muted_account')
    end
  end

  context 'with an accepted quote of a private post the viewer cannot see' do
    let(:quoted_status) { Fabricate(:status, visibility: :private) }
    let(:quote) { Fabricate(:quote, state: :accepted).tap { |quote| quote.update_columns(quoted_status_id: quoted_status.id, quoted_account_id: quoted_status.account_id) }.reload }

    it 'does not expose the quoted post' do
      expect(subject.deep_symbolize_keys)
        .to include(
          quoted_status: nil,
          state: 'unauthorized'
        )
    end
  end

  context 'with an accepted quote of a reblog' do
    let(:reblog) { Fabricate(:status, reblog: Fabricate(:status)) }
    let(:quote) { Fabricate(:quote, state: :accepted).tap { |quote| quote.update_columns(quoted_status_id: reblog.id, quoted_account_id: reblog.account_id) }.reload }

    it 'does not expose the reblog' do
      expect(subject.deep_symbolize_keys)
        .to include(quoted_status: nil)
    end
  end

  context 'with a recursive accepted quote' do
    let(:status) { Fabricate(:status) }
    let(:quote) { Fabricate(:quote, status: status, quoted_status: status, state: :accepted) }

    it 'returns expected values' do
      expect(subject.deep_symbolize_keys)
        .to include(
          quoted_status: include(quote: include(quoted_status_id: status.id.to_s)),
          state: 'accepted'
        )
    end
  end
end
