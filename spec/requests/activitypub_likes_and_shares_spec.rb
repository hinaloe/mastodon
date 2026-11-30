# frozen_string_literal: true

require 'rails_helper'

describe 'ActivityPub likes and shares collections' do
  let(:account) { Fabricate(:account) }
  let(:status) { Fabricate(:status, account: account, visibility: :public) }

  before do
    Fabricate(:favourite, status: status)
    Fabricate(:favourite, status: status)
    Fabricate(:status, reblog: status)
  end

  it 'exposes the number of favourites' do
    get account_status_likes_path(account, status), headers: { 'Accept' => 'application/activity+json' }

    expect(response).to have_http_status(200)
    expect(body_as_json).to include(type: 'Collection', totalItems: 2)
  end

  it 'exposes the number of boosts' do
    get account_status_shares_path(account, status), headers: { 'Accept' => 'application/activity+json' }

    expect(response).to have_http_status(200)
    expect(body_as_json).to include(type: 'Collection', totalItems: 1)
  end

  context 'with a private post' do
    let(:status) { Fabricate(:status, account: account, visibility: :private) }

    it 'returns not found' do
      get account_status_likes_path(account, status), headers: { 'Accept' => 'application/activity+json' }

      expect(response).to have_http_status(404)
    end
  end
end
