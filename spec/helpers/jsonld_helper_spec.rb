# frozen_string_literal: true

require 'rails_helper'

describe JsonLdHelper do
  describe '#equals_or_includes?' do
    it 'returns true when value equals' do
      expect(helper.equals_or_includes?('foo', 'foo')).to be true
    end

    it 'returns false when value does not equal' do
      expect(helper.equals_or_includes?('foo', 'bar')).to be false
    end

    it 'returns true when value is included' do
      expect(helper.equals_or_includes?(%w(foo baz), 'foo')).to be true
    end

    it 'returns false when value is not included' do
      expect(helper.equals_or_includes?(%w(foo baz), 'bar')).to be false
    end
  end

  describe '#first_of_value' do
    context 'value.is_a?(Array)' do
      it 'returns value.first' do
        value = ['a']
        expect(helper.first_of_value(value)).to be 'a'
      end
    end

    context '!value.is_a?(Array)' do
      it 'returns value' do
        value = 'a'
        expect(helper.first_of_value(value)).to be 'a'
      end
    end
  end

  describe '#supported_context?' do
    context "!json.nil? && equals_or_includes?(json['@context'], ActivityPub::TagManager::CONTEXT)" do
      it 'returns true' do
        json = { '@context' => ActivityPub::TagManager::CONTEXT }.as_json
        expect(helper.supported_context?(json)).to be true
      end
    end

    context 'else' do
      it 'returns false' do
        json = nil
        expect(helper.supported_context?(json)).to be false
      end
    end
  end

  describe '#fetch_resource' do
    context 'when the second argument is false' do
      it 'returns resource even if the retrieved ID and the given URI does not match' do
        stub_request(:get, 'https://bob.test/').to_return(body: '{"id": "https://alice.test/"}', headers: { 'Content-Type': 'application/activity+json' })
        stub_request(:get, 'https://alice.test/').to_return(body: '{"id": "https://alice.test/"}', headers: { 'Content-Type': 'application/activity+json' })

        expect(fetch_resource('https://bob.test/', false)).to eq({ 'id' => 'https://alice.test/' })
      end

      it 'returns nil if the object identified by the given URI and the object identified by the retrieved ID does not match' do
        stub_request(:get, 'https://mallory.test/').to_return(body: '{"id": "https://marvin.test/"}', headers: { 'Content-Type': 'application/activity+json' })
        stub_request(:get, 'https://marvin.test/').to_return(body: '{"id": "https://alice.test/"}', headers: { 'Content-Type': 'application/activity+json' })

        expect(fetch_resource('https://mallory.test/', false)).to eq nil
      end
    end

    context 'when the second argument is true' do
      it 'returns nil if the retrieved ID and the given URI does not match' do
        stub_request(:get, 'https://mallory.test/').to_return(body: '{"id": "https://alice.test/"}', headers: { 'Content-Type': 'application/activity+json' })
        expect(fetch_resource('https://mallory.test/', true)).to eq nil
      end

      it 'returns the resource if the retrieved ID matches the given URI' do
        stub_request(:get, 'https://alice.test/').to_return(body: '{"id": "https://alice.test/"}', headers: { 'Content-Type': 'application/activity+json' })
        expect(fetch_resource('https://alice.test/', true)).to eq({ 'id' => 'https://alice.test/' })
      end

      it 'returns nil if the given URI redirects to another host serving a document with that ID' do
        stub_request(:get, 'https://alice.test/redirect').to_return(status: 302, headers: { 'Location' => 'https://mallory.test/' })
        stub_request(:get, 'https://mallory.test/').to_return(body: '{"id": "https://alice.test/redirect"}', headers: { 'Content-Type': 'application/activity+json' })

        expect(fetch_resource('https://alice.test/redirect', true)).to eq nil
        expect(a_request(:get, 'https://mallory.test/')).to_not have_been_made
      end
    end

    context 'when the second argument is false and the retrieved ID redirects' do
      it 'returns nil' do
        stub_request(:get, 'https://bob.test/').to_return(body: '{"id": "https://alice.test/redirect"}', headers: { 'Content-Type': 'application/activity+json' })
        stub_request(:get, 'https://alice.test/redirect').to_return(status: 302, headers: { 'Location' => 'https://mallory.test/' })
        stub_request(:get, 'https://mallory.test/').to_return(body: '{"id": "https://alice.test/redirect"}', headers: { 'Content-Type': 'application/activity+json' })

        expect(fetch_resource('https://bob.test/', false)).to eq nil
      end
    end
  end

  describe '#fetch_resource_without_id_validation' do
    it 'returns nil if the status code is not 200' do
      stub_request(:get, 'https://host.test/').to_return(status: 400, body: '{}', headers: { 'Content-Type': 'application/activity+json' })
      expect(fetch_resource_without_id_validation('https://host.test/')).to eq nil
    end

    it 'returns hash' do
      stub_request(:get, 'https://host.test/').to_return(status: 200, body: '{}', headers: { 'Content-Type': 'application/activity+json' })
      expect(fetch_resource_without_id_validation('https://host.test/')).to eq({})
    end
  end

  context 'compaction and forwarding' do
    let(:json) do
      {
        '@context' => [
          'https://www.w3.org/ns/activitystreams',
          'https://w3id.org/security/v1',
          {
            'obsolete' => 'http://ostatus.org#',
            'convo' => 'obsolete:conversation',
            'new' => 'https://obscure-unreleased-test.joinmastodon.org/#',
          },
        ],
        'type' => 'Create',
        'to' => ['https://www.w3.org/ns/activitystreams#Public'],
        'object' => {
          'id' => 'https://example.com/status',
          'type' => 'Note',
          'inReplyTo' => nil,
          'convo' => 'https://example.com/conversation',
          'tag' => [
            {
              'type' => 'Mention',
              'href' => ['foo'],
            }
          ],
        },
        'signature' => {
          'type' => 'RsaSignature2017',
          'created' => '2022-02-02T12:00:00Z',
          'creator' => 'https://example.com/actor#main-key',
          'signatureValue' => 'some-sig',
        },
      }
    end

    describe '#compact' do
      it 'compacts documents referencing the WebFinger context without fetching it' do
        actor = {
          '@context' => ['https://www.w3.org/ns/activitystreams', 'https://purl.archive.org/socialweb/webfinger'],
          'id' => 'https://example.com/actor',
          'type' => 'Person',
          'webfinger' => 'alice@example.com',
        }

        expect(compact(actor)['type']).to eq 'Person'
        expect(a_request(:get, %r{purl\.archive\.org})).to_not have_been_made
      end

      it 'properly compacts JSON-LD with alternative context definitions' do
        expect(compact(json).dig('object', 'conversation')).to eq 'https://example.com/conversation'
      end

      it 'compacts single-item arrays' do
        expect(compact(json).dig('object', 'tag', 'href')).to eq 'foo'
      end

      it 'compacts the activistreams Public collection' do
        expect(compact(json)['to']).to eq 'as:Public'
      end

      it 'properly copies signature' do
        expect(compact(json)['signature']).to eq json['signature']
      end
    end

    describe 'patch_for_forwarding!' do
      it 'properly patches incompatibilities' do
        json['object'].delete('convo')
        compacted = compact(json)
        patch_for_forwarding!(json, compacted)
        expect(compacted['to']).to eq ['https://www.w3.org/ns/activitystreams#Public']
        expect(compacted.dig('object', 'tag', 0, 'href')).to eq ['foo']
        expect(safe_for_forwarding?(json, compacted)).to eq true
      end
    end

    describe 'safe_for_forwarding?' do
      it 'deems a safe compacting as such' do
        json['object'].delete('convo')
        compacted = compact(json)
        deemed_compatible = patch_for_forwarding!(json, compacted)
        expect(compacted['to']).to eq ['https://www.w3.org/ns/activitystreams#Public']
        expect(safe_for_forwarding?(json, compacted)).to eq true
      end

      it 'deems an unsafe compacting as such' do
        compacted = compact(json)
        deemed_compatible = patch_for_forwarding!(json, compacted)
        expect(compacted['to']).to eq ['https://www.w3.org/ns/activitystreams#Public']
        expect(safe_for_forwarding?(json, compacted)).to eq false
      end

      it 'deems the compacting of a post from Mastodon 5.0 with an interaction policy safe' do
        v5_json = {
          '@context' => [
            'https://www.w3.org/ns/activitystreams',
            {
              'gts' => 'https://gotosocial.org/ns#',
              'interactionPolicy' => { '@id' => 'gts:interactionPolicy', '@type' => '@id' },
              'canQuote' => { '@id' => 'gts:canQuote', '@type' => '@id' },
              'automaticApproval' => { '@id' => 'gts:automaticApproval', '@type' => '@id' },
              'manualApproval' => { '@id' => 'gts:manualApproval', '@type' => '@id' },
              'quote' => { '@id' => 'https://w3id.org/fep/044f#quote', '@type' => '@id' },
              'quoteUri' => 'http://fedibird.com/ns#quoteUri',
              '_misskey_quote' => 'https://misskey-hub.net/ns#_misskey_quote',
              'quoteAuthorization' => { '@id' => 'https://w3id.org/fep/044f#quoteAuthorization', '@type' => '@id' },
            },
          ],
          'id' => 'https://example.com/activity',
          'type' => 'Create',
          'actor' => 'https://example.com/actor',
          'to' => ['https://www.w3.org/ns/activitystreams#Public'],
          'object' => {
            'id' => 'https://example.com/note',
            'type' => 'Note',
            'attributedTo' => 'https://example.com/actor',
            'content' => 'Hello',
            'to' => ['https://www.w3.org/ns/activitystreams#Public'],
            'quote' => 'https://example.org/quoted',
            'quoteUri' => 'https://example.org/quoted',
            '_misskey_quote' => 'https://example.org/quoted',
            'quoteAuthorization' => 'https://example.org/stamp',
            'interactionPolicy' => {
              'canQuote' => {
                'automaticApproval' => ['https://www.w3.org/ns/activitystreams#Public'],
              },
            },
          },
          'signature' => {
            'type' => 'RsaSignature2017',
            'created' => '2022-02-02T12:00:00Z',
            'creator' => 'https://example.com/actor#main-key',
            'signatureValue' => 'some-sig',
          },
        }

        compacted = compact(v5_json)
        patch_for_forwarding!(v5_json, compacted)
        expect(safe_for_forwarding?(v5_json, compacted)).to eq true
      end
    end
  end

  describe '#ambiguous_jsonld_structure?' do
    let(:note) do
      {
        'id' => 'https://example.com/notes/1',
        'type' => 'Note',
        'attributedTo' => 'https://example.com/users/alice',
        'contentMap' => { 'ja' => '<p>こんにちは</p>' },
        'tag' => [
          { 'type' => 'Hashtag', 'href' => 'https://example.com/tags/日本語', 'name' => '#日本語' },
          { 'type' => 'Mention', 'href' => 'https://example.com/users/bob', 'name' => '@bob' },
        ],
        'attachment' => [
          { 'type' => 'Document', 'mediaType' => 'image/png', 'url' => 'https://example.com/media/1.png' },
        ],
        'replies' => {
          'id' => 'https://example.com/notes/1/replies',
          'type' => 'Collection',
          'first' => { 'type' => 'CollectionPage', 'partOf' => 'https://example.com/notes/1/replies', 'items' => [] },
        },
      }
    end

    let(:activity) do
      {
        '@context' => 'https://www.w3.org/ns/activitystreams',
        'id' => 'https://example.com/notes/1/activity',
        'type' => 'Create',
        'actor' => 'https://example.com/users/alice',
        'object' => note,
      }
    end

    it 'returns false for an ordinary activity' do
      expect(helper.ambiguous_jsonld_structure?(activity)).to be false
    end

    it 'returns false when the same id is only referenced several times' do
      activity['object'] = note.merge('inReplyTo' => { 'id' => 'https://example.com/users/alice' }, 'audience' => 'https://example.com/users/alice')
      expect(helper.ambiguous_jsonld_structure?(activity)).to be false
    end

    it 'returns true when a node is split over an array' do
      activity['object'] = [note.slice('id', 'type'), note.except('type')]
      expect(helper.ambiguous_jsonld_structure?(activity)).to be true
    end

    it 'returns true when a node is described again in another place' do
      activity['actor'] = { 'id' => 'https://example.com/users/alice', 'type' => 'Person' }
      activity['object'] = note.merge('attributedTo' => { 'id' => 'https://example.com/users/alice', 'name' => 'Alice' })
      expect(helper.ambiguous_jsonld_structure?(activity)).to be true
    end

    it 'returns true when a node is described again with the @id keyword' do
      activity['object'] = [note, { '@id' => note['id'], 'content' => 'Lorem ipsum' }]
      expect(helper.ambiguous_jsonld_structure?(activity)).to be true
    end

    it 'returns false for a value object with a language under one of our terms' do
      activity['object'] = note.merge('content' => { '@value' => 'Lorem ipsum', '@language' => 'en' })
      expect(helper.ambiguous_jsonld_structure?(activity)).to be false
    end

    it 'returns true for a value object with other keywords under one of our terms' do
      activity['object'] = note.merge('content' => { '@value' => 'Lorem ipsum', '@type' => 'http://www.w3.org/2001/XMLSchema#string' })
      expect(helper.ambiguous_jsonld_structure?(activity)).to be true
    end

    it 'returns false for a typed value object under a full IRI' do
      activity['object'] = note.merge('https://example.com/ns#date' => { '@value' => '2026-12-02', '@type' => 'http://www.w3.org/2001/XMLSchema#date' })
      expect(helper.ambiguous_jsonld_structure?(activity)).to be false
    end
  end
end
