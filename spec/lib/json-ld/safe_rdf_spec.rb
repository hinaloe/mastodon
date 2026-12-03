# frozen_string_literal: true

require 'rails_helper'

RSpec.describe JSON::LD::API do
  describe '.toRdf' do
    let(:context) do
      {
        'as' => 'https://www.w3.org/ns/activitystreams#',
        'id' => '@id',
        'type' => '@type',
        'Note' => 'as:Note',
        'content' => 'as:content',
        'inReplyTo' => { '@id' => 'as:inReplyTo', '@type' => '@id' },
      }
    end

    let(:document) { { '@context' => context, 'id' => 'https://example.com/notes/1', 'type' => 'Note', 'content' => 'Lorem ipsum' } }

    def statements(json, **options)
      described_class.toRdf(json, **options).map(&:to_s).sort
    end

    context 'with a well-formed document' do
      it 'returns the same statements with and without safe mode' do
        expect(statements(document, safe: true)).to eq statements(document)
        expect(statements(document, safe: true).size).to eq 2
      end
    end

    context 'with a statement whose predicate is a blank node' do
      let(:malformed) { document.merge('_:property' => 'Lorem ipsum') }

      it 'drops the statement without safe mode' do
        expect(statements(malformed)).to eq statements(document)
      end

      it 'raises an error in safe mode' do
        expect { statements(malformed, safe: true) }.to raise_error(JSON::LD::JsonLdError, /blank node/)
      end
    end

    context 'with a node whose id is not a valid IRI' do
      let(:malformed) { document.merge('id' => 'https://exa mple.com/notes/1') }

      it 'drops the statements without safe mode' do
        expect(statements(malformed)).to eq []
      end

      it 'raises an error in safe mode' do
        expect { statements(malformed, safe: true) }.to raise_error(JSON::LD::JsonLdError, /invalid statement/)
      end
    end

    context 'with a reference that is not a valid IRI' do
      let(:malformed) { document.merge('inReplyTo' => 'https://exa mple.com/notes/0') }

      it 'drops the statement without safe mode' do
        expect(statements(malformed)).to eq statements(document)
      end

      it 'raises an error in safe mode' do
        expect { statements(malformed, safe: true) }.to raise_error(JSON::LD::JsonLdError, /invalid statement/)
      end
    end

    context 'with an invalid language tag' do
      let(:malformed) { document.merge('content' => { '@value' => 'Lorem ipsum', '@language' => 'not a language' }) }

      it 'raises an error in safe mode' do
        expect { statements(malformed, safe: true) }.to raise_error(JSON::LD::JsonLdError, /invalid statement/)
      end
    end
  end
end
