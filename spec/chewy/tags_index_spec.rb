# frozen_string_literal: true

require 'rails_helper'

describe TagsIndex do
  describe 'index scope' do
    it 'excludes tags longer than the length limit' do
      tag      = Fabricate(:tag, name: 'a' * Tag::HASHTAG_LENGTH_LIMIT)
      long_tag = Fabricate(:tag, name: 'b')
      # Tags stored before the limit was introduced can be longer
      long_tag.update_column(:name, 'b' * (Tag::HASHTAG_LENGTH_LIMIT + 1))

      expect(described_class.adapter.default_scope).to include(tag)
      expect(described_class.adapter.default_scope).to_not include(long_tag)
    end
  end
end
