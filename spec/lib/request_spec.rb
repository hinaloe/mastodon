# frozen_string_literal: true

require 'rails_helper'
require 'securerandom'

describe Request do
  subject { Request.new(:get, 'http://example.com') }

  describe '#headers' do
    it 'returns user agent' do
      expect(subject.headers['User-Agent']).to be_present
    end

    it 'returns the date header' do
      expect(subject.headers['Date']).to be_present
    end

    it 'returns the host header' do
      expect(subject.headers['Host']).to be_present
    end

    it 'does not return virtual request-target header' do
      expect(subject.headers['(request-target)']).to be_nil
    end
  end

  describe '#on_behalf_of' do
    it 'when used, adds signature header' do
      subject.on_behalf_of(Fabricate(:account))
      expect(subject.headers['Signature']).to be_present
    end
  end

  describe '#add_headers' do
    it 'adds headers to the request' do
      subject.add_headers('Test' => 'Foo')
      expect(subject.headers['Test']).to eq 'Foo'
    end
  end

  describe '#perform' do
    context 'with valid host' do
      before { stub_request(:get, 'http://example.com') }

      it 'executes a HTTP request' do
        expect { |block| subject.perform &block }.to yield_control
        expect(a_request(:get, 'http://example.com')).to have_been_made.once
      end

      it 'executes a HTTP request when the first address is private' do
        resolver = double

        allow(resolver).to receive(:getaddresses).with('example.com').and_return(%w(0.0.0.0 2001:4860:4860::8844))
        allow(resolver).to receive(:timeouts=).and_return(nil)
        allow(Resolv::DNS).to receive(:open).and_yield(resolver)

        expect { |block| subject.perform &block }.to yield_control
        expect(a_request(:get, 'http://example.com')).to have_been_made.once
      end

      it 'sets headers' do
        expect { |block| subject.perform &block }.to yield_control
        expect(a_request(:get, 'http://example.com').with(headers: subject.headers)).to have_been_made
      end

      it 'closes underlaying connection' do
        expect_any_instance_of(HTTP::Client).to receive(:close)
        expect { |block| subject.perform &block }.to yield_control
      end

      it 'returns response which implements body_with_limit' do
        subject.perform do |response|
          expect(response).to respond_to :body_with_limit
        end
      end
    end

    context 'with a server that only supports RFC 9421' do
      let(:account) { Fabricate(:account) }

      before do
        # draft-cavage
        stub_request(:get, 'http://example.com')
          .with { |request| request.headers.key?('Signature') && !request.headers.key?('Signature-Input') }
          .to_return(status: 401, body: 'Unauthorized')

        # RFC 9421
        stub_request(:get, 'http://example.com')
          .with { |request| request.headers.key?('Signature') && request.headers.key?('Signature-Input') }
          .to_return(status: 200, body: 'lorem ipsum')
      end

      it 'retries once with a valid RFC 9421 signature and yields the second response', :aggregate_failures do
        expect(subject.on_behalf_of(account).perform { |response| response.code }).to eq 200

        expect(a_request(:get, 'http://example.com').with { |request| !request.headers.key?('Signature-Input') }).to have_been_made.once
        expect(a_request(:get, 'http://example.com').with { |request| request.headers.key?('Signature-Input') && !request.headers.key?('Digest') && rfc9421_verified?(request, account.keypair, target_uri: 'http://example.com/') }).to have_been_made.once
      end

      it 'keeps the key ID format' do
        subject.on_behalf_of(account, :acct).perform

        expect(a_request(:get, 'http://example.com').with { |request| request.headers['Signature-Input'].to_s.include?(%(keyid="acct:#{account.username}@#{Rails.configuration.x.local_domain}")) }).to have_been_made.once
      end

      it 'does not retry when not signing', :aggregate_failures do
        stub_request(:get, 'http://example.com')
          .with { |request| !request.headers.key?('Signature') }
          .to_return(status: 401)

        expect(subject.perform { |response| response.code }).to eq 401
        expect(a_request(:get, 'http://example.com')).to have_been_made.once
      end
    end

    context 'with a server that rejects both signatures' do
      let(:account) { Fabricate(:account) }

      before { stub_request(:get, 'http://example.com').to_return(status: 400) }

      it 'retries only once and yields the second response', :aggregate_failures do
        expect(subject.on_behalf_of(account).perform { |response| response.code }).to eq 400
        expect(a_request(:get, 'http://example.com')).to have_been_made.twice
      end
    end

    context 'with a server that accepts draft-cavage signatures' do
      let(:account) { Fabricate(:account) }

      before { stub_request(:get, 'http://example.com').to_return(status: 200) }

      it 'does not retry', :aggregate_failures do
        expect(subject.on_behalf_of(account).perform { |response| response.code }).to eq 200
        expect(a_request(:get, 'http://example.com')).to have_been_made.once
        expect(a_request(:get, 'http://example.com').with { |request| request.headers.key?('Signature-Input') }).to_not have_been_made
      end
    end

    context 'with a POST to a server that only supports RFC 9421' do
      subject { Request.new(:post, 'https://example.com/inbox#fragment', body: 'Hello world') }

      let(:account) { Fabricate(:account) }

      before do
        stub_request(:post, %r{\Ahttps://example.com/inbox})
          .with { |request| !request.headers.key?('Signature-Input') }
          .to_return(status: 401)
        stub_request(:post, %r{\Ahttps://example.com/inbox})
          .with { |request| request.headers.key?('Signature-Input') }
          .to_return(status: 202)
      end

      it 'signs @target-uri without the fragment and covers Content-Digest', :aggregate_failures do
        expect(subject.on_behalf_of(account).perform { |response| response.code }).to eq 202

        expect(a_request(:post, %r{\Ahttps://example.com/inbox}).with { |request|
          request.headers['Content-Digest'] == "sha-256=:#{Digest::SHA256.base64digest('Hello world')}:" &&
            !request.headers.key?('Digest') &&
            request.headers['Signature-Input'].start_with?('sig1=("@method" "@target-uri" "content-digest")') &&
            rfc9421_verified?(request, account.keypair, target_uri: 'https://example.com/inbox')
        }).to have_been_made.once
      end
    end

    context 'with a bodiless POST to a server that only supports RFC 9421' do
      subject { Request.new(:post, 'https://example.com/claim') }

      let(:account) { Fabricate(:account) }

      before do
        stub_request(:post, 'https://example.com/claim')
          .with { |request| !request.headers.key?('Signature-Input') }
          .to_return(status: 401)
        stub_request(:post, 'https://example.com/claim')
          .with { |request| request.headers.key?('Signature-Input') }
          .to_return(status: 200)
      end

      it 'covers the Content-Digest of the empty body, as Mastodon requires on POST' do
        subject.on_behalf_of(account).perform

        expect(a_request(:post, 'https://example.com/claim').with { |request|
          request.headers['Content-Digest'] == "sha-256=:#{Digest::SHA256.base64digest('')}:" &&
            rfc9421_verified?(request, account.keypair, target_uri: 'https://example.com/claim')
        }).to have_been_made.once
      end
    end

    context 'with a non-default port and a server that only supports RFC 9421' do
      subject { Request.new(:get, 'http://example.com:8080/inbox') }

      let(:account) { Fabricate(:account) }

      before do
        stub_request(:get, 'http://example.com:8080/inbox')
          .with { |request| !request.headers.key?('Signature-Input') }
          .to_return(status: 401)
        stub_request(:get, 'http://example.com:8080/inbox')
          .with { |request| request.headers.key?('Signature-Input') }
          .to_return(status: 200)
      end

      it 'sends the port in Host, from which the receiver rebuilds @target-uri', :aggregate_failures do
        subject.on_behalf_of(account).perform

        expect(a_request(:get, 'http://example.com:8080/inbox').with { |request| !request.headers.key?('Signature-Input') && request.headers['Host'] == 'example.com' }).to have_been_made.once
        expect(a_request(:get, 'http://example.com:8080/inbox').with { |request|
          request.headers['Host'] == 'example.com:8080' &&
            rfc9421_verified?(request, account.keypair, target_uri: 'http://example.com:8080/inbox')
        }).to have_been_made.once
      end
    end

    context 'with a persistent connection to a server that only supports RFC 9421' do
      around do |example|
        WebMock.disable!
        example.run
        WebMock.enable!
      end

      let(:account) { Fabricate(:account) }
      let(:server) { TCPServer.new('127.0.0.1', 0) }
      let(:origin) { "http://127.0.0.1:#{server.addr[1]}" }

      # Answers two requests on a single accepted connection: 401 with a body
      # to the first one, 200 to the second
      def serve_two_requests(server, received)
        Thread.new do
          socket = server.accept

          [['401 Unauthorized', 'Unauthorized' * 100], ['200 OK', 'ok']].each do |status, body|
            head = +''
            while (line = socket.gets) && line != "\r\n"
              head << line
            end
            received << head

            socket.write("HTTP/1.1 #{status}\r\nContent-Length: #{body.bytesize}\r\nConnection: keep-alive\r\n\r\n#{body}")
          end
        ensure
          socket&.close
        end
      end

      it 'reads off the first response and retries on the same connection', :aggregate_failures do
        allow(PrivateAddressCheck).to receive(:private_address?).and_return(false)

        received = Queue.new
        thread   = serve_two_requests(server, received)
        client   = Request.http_client.persistent(origin)

        begin
          code = Request.new(:get, "#{origin}/inbox", http_client: client).on_behalf_of(account).perform(&:code)
        ensure
          client.close
        end

        expect(thread.join(5)).to_not be_nil
        expect(code).to eq 200
        expect(received.size).to eq 2
        expect(received.pop(timeout: 1).to_s.downcase).to_not include('signature-input:')
        expect(received.pop(timeout: 1).to_s.downcase).to include('signature-input:')
      ensure
        server.close
      end
    end

    context 'with private host' do
      around do |example|
        WebMock.disable!
        example.run
        WebMock.enable!
      end

      it 'raises Mastodon::ValidationError' do
        resolver = double

        allow(resolver).to receive(:getaddresses).with('example.com').and_return(%w(0.0.0.0 2001:db8::face))
        allow(resolver).to receive(:timeouts=).and_return(nil)
        allow(Resolv::DNS).to receive(:open).and_yield(resolver)

        expect { subject.perform }.to raise_error Mastodon::ValidationError
      end
    end
  end

  describe "response's body_with_limit method" do
    it 'rejects body more than 1 megabyte by default' do
      stub_request(:any, 'http://example.com').to_return(body: SecureRandom.random_bytes(2.megabytes))
      expect { subject.perform { |response| response.body_with_limit } }.to raise_error Mastodon::LengthValidationError
    end

    it 'accepts body less than 1 megabyte by default' do
      stub_request(:any, 'http://example.com').to_return(body: SecureRandom.random_bytes(2.kilobytes))
      expect { subject.perform { |response| response.body_with_limit } }.not_to raise_error
    end

    it 'rejects body by given size' do
      stub_request(:any, 'http://example.com').to_return(body: SecureRandom.random_bytes(2.kilobytes))
      expect { subject.perform { |response| response.body_with_limit(1.kilobyte) } }.to raise_error Mastodon::LengthValidationError
    end

    it 'rejects too large chunked body' do
      stub_request(:any, 'http://example.com').to_return(body: SecureRandom.random_bytes(2.megabytes), headers: { 'Transfer-Encoding' => 'chunked' })
      expect { subject.perform { |response| response.body_with_limit } }.to raise_error Mastodon::LengthValidationError
    end

    it 'rejects too large monolithic body' do
      stub_request(:any, 'http://example.com').to_return(body: SecureRandom.random_bytes(2.megabytes), headers: { 'Content-Length' => 2.megabytes })
      expect { subject.perform { |response| response.body_with_limit } }.to raise_error Mastodon::LengthValidationError
    end

    it 'uses binary encoding if Content-Type does not tell encoding' do
      stub_request(:any, 'http://example.com').to_return(body: '', headers: { 'Content-Type' => 'text/html' })
      expect(subject.perform { |response| response.body_with_limit.encoding }).to eq Encoding::BINARY
    end

    it 'uses binary encoding if Content-Type tells unknown encoding' do
      stub_request(:any, 'http://example.com').to_return(body: '', headers: { 'Content-Type' => 'text/html; charset=unknown' })
      expect(subject.perform { |response| response.body_with_limit.encoding }).to eq Encoding::BINARY
    end

    it 'uses encoding specified by Content-Type' do
      stub_request(:any, 'http://example.com').to_return(body: '', headers: { 'Content-Type' => 'text/html; charset=UTF-8' })
      expect(subject.perform { |response| response.body_with_limit.encoding }).to eq Encoding::UTF_8
    end
  end

  private

  # Checks an RFC 9421 signature by rebuilding its signature base by hand
  # (RFC 9421 section 2.5) instead of with linzer, which produced it
  def rfc9421_verified?(request, keypair, target_uri:)
    signature_input = request.headers['Signature-Input'].to_s
    match = /\Asig1=(?<params>\((?<components>[^)]*)\).*)\z/.match(signature_input)
    return false if match.nil?

    values = { '@method' => request.method.to_s.upcase, '@target-uri' => target_uri, 'content-digest' => request.headers['Content-Digest'] }
    components = match[:components].split.map { |component| component.delete('"') }
    signature_base = components.map { |component| "\"#{component}\": #{values.fetch(component)}" }
    signature_base << "\"@signature-params\": #{match[:params]}"

    signature = Base64.strict_decode64(request.headers['Signature'].to_s[/\Asig1=:(.*):\z/, 1].to_s)
    keypair.public_key.verify(OpenSSL::Digest.new('SHA256'), signature, signature_base.join("\n"))
  end
end
