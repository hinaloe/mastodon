# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActivityPub::Parser::MediaAttachmentParser do
  subject { described_class.new(json) }

  context 'when the url is a list of links with media types' do
    let(:json) do
      {
        'type' => 'Document',
        'url' => [
          { 'type' => 'Link', 'mediaType' => 'image/png', 'href' => 'https://example.com/image.png' },
        ],
      }
    end

    it 'uses the href and media type of the link' do
      expect(subject.remote_url).to eq 'https://example.com/image.png'
      expect(subject.file_content_type).to eq 'image/png'
    end
  end

  context 'when the url is a single link object' do
    let(:json) do
      { 'type' => 'Document', 'url' => { 'type' => 'Link', 'href' => 'https://example.com/image.png' } }
    end

    it 'uses the href of the link' do
      expect(subject.remote_url).to eq 'https://example.com/image.png'
    end
  end

  context 'when the description is a language-tagged string' do
    let(:json) do
      {
        'type' => 'Document',
        'url' => 'https://example.com/image.png',
        'name' => { '@value' => 'A cat', '@language' => 'en' },
      }
    end

    it 'uses the string value' do
      expect(subject.description).to eq 'A cat'
    end
  end

  context 'when the description is only given as a map of languages' do
    let(:json) do
      {
        'type' => 'Document',
        'url' => 'https://example.com/image.png',
        'nameMap' => { 'en' => 'A cat' },
      }
    end

    it 'uses the first translation' do
      expect(subject.description).to eq 'A cat'
    end
  end
end
