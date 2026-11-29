# frozen_string_literal: true

require 'rails_helper'

RSpec.describe REST::ShallowQuoteSerializer do
  subject do
    JSON.parse(ActiveModelSerializers::SerializableResource.new(quote, serializer: described_class, scope: current_user, scope_name: :current_user).to_json)
  end

  let(:current_user) { Fabricate(:user) }
  let(:quote) { Fabricate(:quote) }

  context 'with a pending quote' do
    it 'returns expected values' do
      expect(subject.deep_symbolize_keys)
        .to include(
          quoted_status_id: nil,
          state: 'pending'
        )
      expect(subject.deep_symbolize_keys)
        .to_not have_key(:quoted_status)
    end
  end

  context 'with an accepted quote' do
    let(:quote) { Fabricate(:quote, state: :accepted) }

    it 'returns expected values' do
      expect(subject.deep_symbolize_keys)
        .to include(
          quoted_status_id: quote.quoted_status_id.to_s,
          state: 'accepted'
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
          quoted_status_id: nil,
          state: 'unauthorized'
        )
    end
  end
end
