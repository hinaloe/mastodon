# frozen_string_literal: true

require 'rails_helper'

describe 'Devise configuration' do
  it 'does not authenticate users through HTTP Basic auth with any strategy' do
    expect(Devise.http_authenticatable).to be false
    expect(User.http_authenticatable?(:pam)).to be false
    expect(User.http_authenticatable?(:database)).to be false
  end
end
