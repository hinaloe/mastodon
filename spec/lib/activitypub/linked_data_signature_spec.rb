require 'rails_helper'

RSpec.describe ActivityPub::LinkedDataSignature do
  include JsonLdHelper

  let!(:sender) { Fabricate(:account, uri: 'http://example.com/alice') }

  let(:raw_json) do
    {
      '@context' => 'https://www.w3.org/ns/activitystreams',
      'id' => 'http://example.com/hello-world',
    }
  end

  let(:json) { raw_json.merge('signature' => signature) }

  subject { described_class.new(json) }

  before do
    stub_jsonld_contexts!
  end

  describe '#verify_account!' do
    context 'when signature matches' do
      let(:raw_signature) do
        {
          'creator' => 'http://example.com/alice',
          'created' => '2017-09-23T20:21:34Z',
        }
      end

      let(:signature) { raw_signature.merge('type' => 'RsaSignature2017', 'signatureValue' => sign(sender, raw_signature, raw_json)) }

      it 'returns creator' do
        expect(subject.verify_account!).to eq sender
      end
    end

    context 'when local account record is missing a public key' do
      let(:raw_signature) do
        {
          'creator' => 'http://example.com/alice',
          'created' => '2017-09-23T20:21:34Z',
        }
      end

      let(:signature) { raw_signature.merge('type' => 'RsaSignature2017', 'signatureValue' => sign(sender, raw_signature, raw_json)) }

      let(:service_stub) { instance_double(ActivityPub::FetchRemoteKeyService) }

      before do
        # Ensure signature is computed with the old key
        signature

        # Unset key
        old_key = sender.public_key
        sender.update!(private_key: '', public_key: '')

        allow(ActivityPub::FetchRemoteKeyService).to receive(:new).and_return(service_stub)

        allow(service_stub).to receive(:call).with('http://example.com/alice') do
          sender.update!(public_key: old_key)
          sender
        end
      end

      it 'fetches key and returns creator' do
        expect(subject.verify_account!).to eq sender
        expect(service_stub).to have_received(:call).with('http://example.com/alice').once
      end
    end

    context 'when signature is missing' do
      let(:signature) { nil }

      it 'returns nil' do
        expect(subject.verify_account!).to be_nil
      end
    end

    context 'when signature is tampered' do
      let(:raw_signature) do
        {
          'creator' => 'http://example.com/alice',
          'created' => '2017-09-23T20:21:34Z',
        }
      end

      let(:signature) { raw_signature.merge('type' => 'RsaSignature2017', 'signatureValue' => 's69F3mfddd99dGjmvjdjjs81e12jn121Gkm1') }

      it 'returns nil' do
        expect(subject.verify_account!).to be_nil
      end
    end

    context 'with a realistic activity' do
      let(:raw_json) { realistic_activity }
      let(:json) { described_class.new(raw_json).sign!(sender) }

      it 'returns creator' do
        expect(subject.verify_account!).to eq sender
      end
    end

    context 'when a signed activity is reshaped into an ambiguous document' do
      # Each of these describes the very same RDF dataset as the signed
      # activity, so the signature matches, but code reading the JSON tree
      # would see something else.
      let(:signature) { described_class.new(realistic_activity).sign!(sender)['signature'] }

      shared_examples 'an ambiguous document' do
        it 'canonicalizes to the same dataset as the signed activity' do
          expect(canonicalize(raw_json)).to eq canonicalize(realistic_activity)
        end

        it 'returns nil' do
          expect(subject.verify_account!).to be_nil
        end
      end

      context 'when the object is split over an array' do
        let(:raw_json) do
          note = realistic_activity['object']
          realistic_activity.merge('object' => [note.slice('id', 'type'), note.except('type')])
        end

        it_behaves_like 'an ambiguous document'
      end

      context 'when a node is described again in another place' do
        let(:raw_json) do
          activity = realistic_activity
          activity['object'] = activity['object'].merge('attributedTo' => { 'id' => 'http://example.com/alice', 'name' => 'Alice' })
          activity['actor'] = { 'id' => 'http://example.com/alice', 'type' => 'Person' }
          activity
        end

        let(:signature) do
          activity = realistic_activity
          activity['actor'] = { 'id' => 'http://example.com/alice', 'type' => 'Person', 'name' => 'Alice' }
          described_class.new(activity).sign!(sender)['signature']
        end

        it 'canonicalizes to the same dataset as the signed activity' do
          signed = realistic_activity.merge('actor' => { 'id' => 'http://example.com/alice', 'type' => 'Person', 'name' => 'Alice' })
          expect(canonicalize(raw_json)).to eq canonicalize(signed)
        end

        it 'returns nil' do
          expect(subject.verify_account!).to be_nil
        end
      end

      context 'when a value object with a type is used under one of our terms' do
        let(:raw_json) do
          activity = realistic_activity
          activity['object']['content'] = { '@value' => activity['object']['content'], '@type' => 'http://www.w3.org/2001/XMLSchema#string' }
          activity
        end

        it_behaves_like 'an ambiguous document'
      end
    end

    context 'when an undeclared term is added to a signed activity' do
      # The ActivityStreams context maps undeclared terms to blank node
      # predicates through `"@vocab": "_:"`, and these used to be dropped.
      let(:signature) { described_class.new(realistic_activity).sign!(sender)['signature'] }

      let(:raw_json) do
        activity = realistic_activity
        activity['object']['quoteUrl'] = 'http://example.com/bob/statuses/1'
        activity
      end

      it 'raises an error instead of verifying the document' do
        expect { subject.verify_account! }.to raise_error(JSON::LD::JsonLdError, /blank node/)
      end
    end

    context 'when malformed nodes are added to a signed activity' do
      # Statements that are not valid RDF used to be dropped silently, so they
      # were not covered by the signature.
      let(:signature) { described_class.new(realistic_activity).sign!(sender)['signature'] }

      let(:raw_json) do
        activity = realistic_activity
        activity['object']['tag'] << { 'id' => 'https://exa mple.com/tags/1', 'type' => 'Mention', 'href' => 'http://example.com/bob', 'name' => '@bob' }
        activity
      end

      it 'raises an error instead of verifying the document' do
        expect { subject.verify_account! }.to raise_error(JSON::LD::JsonLdError)
      end
    end
  end

  describe '#sign!' do
    subject { described_class.new(raw_json).sign!(sender) }

    it 'returns a hash' do
      expect(subject).to be_a Hash
    end

    it 'contains signature' do
      expect(subject['signature']).to be_a Hash
      expect(subject['signature']['signatureValue']).to be_present
    end

    it 'can be verified again' do
      expect(described_class.new(subject).verify_account!).to eq sender
    end

    it 'adds the security context that defines the signature terms' do
      expect(Array(subject['@context'])).to include('https://w3id.org/security/v1')
    end
  end

  def realistic_activity
    {
      '@context' => [
        'https://www.w3.org/ns/activitystreams',
        {
          'Hashtag' => 'as:Hashtag',
          'sensitive' => 'as:sensitive',
        },
      ],
      'id' => 'http://example.com/alice/statuses/1/activity',
      'type' => 'Create',
      'actor' => 'http://example.com/alice',
      'published' => '2026-12-02T12:00:00Z',
      'to' => ['https://www.w3.org/ns/activitystreams#Public'],
      'cc' => ['http://example.com/alice/followers', 'http://example.com/bob'],
      'object' => {
        'id' => 'http://example.com/alice/statuses/1',
        'type' => 'Note',
        'published' => '2026-12-02T12:00:00Z',
        'attributedTo' => 'http://example.com/alice',
        'to' => ['https://www.w3.org/ns/activitystreams#Public'],
        'cc' => ['http://example.com/alice/followers', 'http://example.com/bob'],
        'sensitive' => false,
        'content' => '<p>こんにちは <a href="http://example.com/tags/日本語">#日本語</a></p>',
        'contentMap' => { 'ja' => '<p>こんにちは <a href="http://example.com/tags/日本語">#日本語</a></p>' },
        'tag' => [
          { 'type' => 'Hashtag', 'href' => 'http://example.com/tags/日本語', 'name' => '#日本語' },
          { 'type' => 'Mention', 'href' => 'http://example.com/bob', 'name' => '@bob@example.com' },
        ],
        'attachment' => [
          { 'type' => 'Document', 'mediaType' => 'image/png', 'url' => 'http://example.com/media/1.png', 'name' => '代替テキスト' },
        ],
        'replies' => {
          'id' => 'http://example.com/alice/statuses/1/replies',
          'type' => 'Collection',
          'first' => {
            'type' => 'CollectionPage',
            'next' => 'http://example.com/alice/statuses/1/replies?page=true',
            'partOf' => 'http://example.com/alice/statuses/1/replies',
            'items' => [],
          },
        },
      },
    }
  end

  def sign(from_account, options, document)
    options_hash   = Digest::SHA256.hexdigest(canonicalize(options.merge('@context' => ActivityPub::LinkedDataSignature::CONTEXT)))
    document_hash  = Digest::SHA256.hexdigest(canonicalize(document))
    to_be_verified = options_hash + document_hash
    Base64.strict_encode64(from_account.keypair.sign(OpenSSL::Digest.new('SHA256'), to_be_verified))
  end
end
