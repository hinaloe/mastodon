# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ActivityPub::Parser::StatusParser do
  subject { described_class.new(json) }

  let(:json) do
    {
      'id' => 'https://example.com/note',
      'type' => 'Note',
      'contentMap' => { language => 'Hello' },
    }
  end

  describe '#language' do
    context 'with a known language' do
      let(:language) { 'ja' }

      it 'keeps it' do
        expect(subject.language).to eq 'ja'
      end
    end

    context 'with a known language in another case' do
      let(:language) { 'JA' }

      it 'normalizes the case' do
        expect(subject.language).to eq 'ja'
      end
    end

    context 'with a regional variant' do
      let(:language) { 'zh-TW' }

      it 'falls back to the base language' do
        expect(subject.language).to eq 'zh'
      end
    end

    context 'with a malformed language' do
      let(:language) { '-' }

      it 'keeps it as is' do
        expect(subject.language).to eq '-'
      end
    end

    context 'with an unknown language' do
      let(:language) { 'xx-YY' }

      it 'keeps it as is' do
        expect(subject.language).to eq 'xx-YY'
      end
    end
  end
end
