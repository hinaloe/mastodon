# frozen_string_literal: true

require 'rails_helper'

RSpec.describe StatusStat do
  describe 'untrusted counts' do
    it 'clamps out-of-range values' do
      status_stat = Fabricate(:status, account: Fabricate(:account, domain: 'example.com')).status_stat
      status_stat.update!(untrusted_favourites_count: -5, untrusted_reblogs_count: 10**12)

      expect(status_stat.reload.untrusted_favourites_count).to eq 0
      expect(status_stat.untrusted_reblogs_count).to eq StatusStat::MAX_UNTRUSTED_COUNT
    end
  end
end
