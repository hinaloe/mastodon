# frozen_string_literal: true

require 'rails_helper'
require 'pundit/rspec'

RSpec.describe CollectionPolicy do
  let(:subject) { described_class }
  let(:collection) { Fabricate(:remote_collection) }
  let(:account) { Fabricate(:account) }

  permissions :show? do
    it 'permits anonymous and unblocked accounts' do
      expect(subject).to permit(nil, collection)
      expect(subject).to permit(account, collection)
    end

    it 'denies accounts blocked by the author' do
      collection.account.block!(account)

      expect(subject).to_not permit(account, collection)
    end

    it 'denies accounts of domains blocked by the author' do
      remote = Fabricate(:account, domain: 'blocked.example')
      collection.account.block_domain!('blocked.example')

      expect(subject).to_not permit(remote, collection)
    end

    it 'denies everyone when the author is suspended' do
      collection.account.suspend!

      expect(subject).to_not permit(nil, collection)
      expect(subject).to_not permit(account, collection)
    end
  end
end
