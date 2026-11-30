# frozen_string_literal: true

require 'rails_helper'
require 'pundit/rspec'

RSpec.describe CollectionItemPolicy do
  let(:subject) { described_class }
  let(:collection_item) { Fabricate(:collection_item) }

  permissions :revoke? do
    it 'permits the featured account' do
      expect(subject).to permit(collection_item.account, collection_item)
    end

    it 'denies others' do
      expect(subject).to_not permit(Fabricate(:account), collection_item)
      expect(subject).to_not permit(nil, collection_item)
    end

    it 'denies items without account' do
      expect(subject).to_not permit(Fabricate(:account), Fabricate(:unverified_remote_collection_item))
    end
  end
end
