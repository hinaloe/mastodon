# frozen_string_literal: true

require 'rails_helper'

# See GHSA-38fc-4fgh-83hr: logged-out visitors are redirected from legacy web
# app paths, and a crafted path must not send them to another host.
describe 'Legacy web app redirects for logged-out visitors' do
  %w(
    /web//evil.example/x.json
    /web///evil.example/x.json
    /web/tags//evil.example
    /deck//evil.example/x.json
  ).each do |path|
    it "does not redirect #{path} to another host" do
      get path

      if response.redirect?
        location = URI.parse(response.location)
        expect(location.host).to eq 'www.example.com'
      else
        expect(response).to have_http_status(404)
      end
    end
  end

  it 'redirects a tag name containing slashes to the local tag page' do
    get '/web/tags/%2F%2Fevil.example'

    expect(response).to redirect_to('/tags/%2F%2Fevil.example')
  end
end
