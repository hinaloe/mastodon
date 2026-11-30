# frozen_string_literal: true

require 'rails_helper'

describe ApplicationController, type: :controller do
  controller do
    include SignatureVerification

    def success
      head 200
    end

    def alternative_success
      head 200
    end
  end

  before do
    routes.draw { match via: [:get, :post], 'success' => 'anonymous#success' }
  end

  context 'without signature header' do
    before do
      get :success
    end

    describe '#signed_request?' do
      it 'returns false' do
        expect(controller.signed_request?).to be false
      end
    end

    describe '#signed_request_account' do
      it 'returns nil' do
        expect(controller.signed_request_account).to be_nil
      end
    end
  end

  # Production logs signature_key_id through lograge on every signed request,
  # so it must never raise
  context 'with an RFC 9421 signature' do
    let(:signature_input) { 'sig1=("@method" "@target-uri");created=1703066400;keyid="https://example.com/actor#main-key"' }

    before do
      get :success

      request.headers['Signature-Input'] = signature_input
    end

    describe '#signature_key_id' do
      it 'returns the keyid' do
        request.headers['Signature'] = 'sig1=:AAAA:'
        expect(controller.signature_key_id).to eq 'https://example.com/actor#main-key'
      end

      it 'returns nil for a malformed signature' do
        request.headers['Signature'] = 'sig1=1'
        expect(controller.signature_key_id).to be_nil
      end
    end
  end

  context 'with signature header' do
    let!(:author) { Fabricate(:account, domain: 'example.com', uri: 'https://example.com/actor') }

    context 'without body' do
      before do
        get :success

        fake_request = Request.new(:get, request.url)
        fake_request.on_behalf_of(author)

        request.headers.merge!(fake_request.headers)
      end

      describe '#signed_request?' do
        it 'returns true' do
          expect(controller.signed_request?).to be true
        end
      end

      describe '#signed_request_account' do
        it 'returns an account' do
          expect(controller.signed_request_account).to eq author
        end

        it 'returns nil when path does not match' do
          request.path = '/alternative-path'
          request.set_header('ORIGINAL_FULLPATH', '/alternative-path')
          expect(controller.signed_request_account).to be_nil
        end

        it 'returns nil when method does not match' do
          post :success
          expect(controller.signed_request_account).to be_nil
        end
      end
    end

    context 'with a query string' do
      let(:date) { Time.now.utc.httpdate }

      def sign_request(request_target)
        signed_string = "(request-target): get #{request_target}\nhost: #{request.host}\ndate: #{date}"
        signature     = Base64.strict_encode64(author.keypair.sign(OpenSSL::Digest.new('SHA256'), signed_string))

        request.headers['Date']      = date
        request.headers['Signature'] = "keyId=\"#{author.uri}#main-key\",algorithm=\"rsa-sha256\",headers=\"(request-target) host date\",signature=\"#{signature}\""
      end

      before do
        get :success, params: { foo: 'bar' }
      end

      it 'accepts a signature covering the query string, as Mastodon 4.3 and later send' do
        sign_request('/success?foo=bar')
        expect(controller.signed_request_account).to eq author
      end

      it 'accepts a signature covering the path alone, as older versions send' do
        sign_request('/success')
        expect(controller.signed_request_account).to eq author
      end

      it 'rejects a signature covering another query string' do
        stub_request(:get, 'https://example.com/actor').to_return(status: 404)
        sign_request('/success?foo=baz')
        expect(controller.signed_request_account).to be_nil
      end
    end

    context 'with request older than a day' do
      before do
        get :success

        fake_request = Request.new(:get, request.url)
        fake_request.add_headers({ 'Date' => 2.days.ago.utc.httpdate })
        fake_request.on_behalf_of(author)

        request.headers.merge!(fake_request.headers)
      end

      describe '#signed_request?' do
        it 'returns true' do
          expect(controller.signed_request?).to be true
        end
      end

      describe '#signed_request_account' do
        it 'returns nil' do
          expect(controller.signed_request_account).to be_nil
        end
      end
    end

    context 'with inaccessible key' do
      before do
        get :success

        author = Fabricate(:account, domain: 'localhost:5000', uri: 'http://localhost:5000/actor')
        fake_request = Request.new(:get, request.url)
        fake_request.on_behalf_of(author)
        author.destroy

        request.headers.merge!(fake_request.headers)

        stub_request(:get, 'http://localhost:5000/actor#main-key').to_raise(Mastodon::HostValidationError)
      end

      describe '#signed_request?' do
        it 'returns true' do
          expect(controller.signed_request?).to be true
        end
      end

      describe '#signed_request_account' do
        it 'returns nil' do
          expect(controller.signed_request_account).to be_nil
        end
      end
    end

    context 'with body' do
      before do
        post :success, body: 'Hello world'

        fake_request = Request.new(:post, request.url, body: 'Hello world')
        fake_request.on_behalf_of(author)

        request.headers.merge!(fake_request.headers)
      end

      describe '#signed_request?' do
        it 'returns true' do
          expect(controller.signed_request?).to be true
        end
      end

      describe '#signed_request_account' do
        it 'returns an account' do
          expect(controller.signed_request_account).to eq author
        end

        it 'returns nil when path does not match' do
          request.path = '/alternative-path'
          request.set_header('ORIGINAL_FULLPATH', '/alternative-path')
          expect(controller.signed_request_account).to be_nil
        end

        it 'returns nil when method does not match' do
          get :success
          expect(controller.signed_request_account).to be_nil
        end

        it 'returns nil when body has been tampered' do
          post :success, body: 'doo doo doo'
          expect(controller.signed_request_account).to be_nil
        end
      end
    end
  end
end
