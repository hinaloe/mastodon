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

  describe 'quotes' do
    subject { described_class.new({ 'id' => 'https://example.com/note', 'type' => 'Note', 'content' => 'Hello' }.merge(quote_attributes)) }

    context 'without a quote' do
      let(:quote_attributes) { {} }

      it 'is not a quote' do
        expect(subject.quote?).to be false
        expect(subject.quote_uri).to be_nil
      end
    end

    context 'with a FEP-044f quote and authorization' do
      let(:quote_attributes) { { 'quote' => 'https://example.org/quoted', 'quoteAuthorization' => 'https://example.org/stamp' } }

      it 'reads the quote' do
        expect(subject).to have_attributes(
          quote?: true,
          legacy_quote?: false,
          deleted_quote?: false,
          quote_uri: 'https://example.org/quoted',
          quote_approval_uri: 'https://example.org/stamp',
          quoted_object: 'https://example.org/quoted'
        )
      end
    end

    context 'with an inlined quoted object' do
      let(:quote_attributes) { { 'quote' => { 'id' => 'https://example.org/quoted', 'type' => 'Note' }, 'quoteAuthorization' => { 'id' => 'https://example.org/stamp' } } }

      it 'reads the URIs of the objects' do
        expect(subject.quote_uri).to eq 'https://example.org/quoted'
        expect(subject.quote_approval_uri).to eq 'https://example.org/stamp'
        expect(subject.quoted_object).to eq('id' => 'https://example.org/quoted', 'type' => 'Note')
      end
    end

    context 'with values which are not URIs' do
      let(:quote_attributes) { { 'quote' => 1234, 'quoteUri' => 'https://example.org/quoted', 'quoteAuthorization' => [{ 'type' => 'QuoteAuthorization' }] } }

      it 'ignores them' do
        expect(subject.quote_uri).to eq 'https://example.org/quoted'
        expect(subject.quote_approval_uri).to be_nil
      end
    end

    context 'with a quote of a deleted post' do
      let(:quote_attributes) { { 'quote' => { 'type' => 'Tombstone' } } }

      it 'is a deleted quote' do
        expect(subject.quote?).to be true
        expect(subject.deleted_quote?).to be true
        expect(subject.quote_uri).to be_nil
      end
    end

    %w(_misskey_quote quoteUrl quoteUri).each do |key|
      context "with a legacy #{key} quote" do
        let(:quote_attributes) { { key => 'https://example.org/quoted' } }

        it 'is a legacy quote' do
          expect(subject).to have_attributes(quote?: true, legacy_quote?: true, quote_uri: 'https://example.org/quoted', quote_approval_uri: nil)
        end
      end
    end
  end

  describe '#quote_policy' do
    subject do
      described_class.new(
        json,
        followers_collection: 'https://example.com/users/alice/followers',
        following_collection: 'https://example.com/users/alice/following',
        actor_uri: 'https://example.com/users/alice'
      ).quote_policy
    end

    let(:public_flag) { InteractionPolicy::POLICY_FLAGS[:public] }
    let(:followers_flag) { InteractionPolicy::POLICY_FLAGS[:followers] }
    let(:following_flag) { InteractionPolicy::POLICY_FLAGS[:following] }
    let(:unsupported_flag) { InteractionPolicy::POLICY_FLAGS[:unsupported_policy] }
    let(:json) { { 'id' => 'https://example.com/note', 'type' => 'Note', 'interactionPolicy' => interaction_policy } }

    context 'without a policy' do
      let(:interaction_policy) { nil }

      it 'does not let anybody quote the post' do
        expect(subject).to eq 0
      end
    end

    context 'with a malformed policy' do
      let(:interaction_policy) { { 'canQuote' => 'https://www.w3.org/ns/activitystreams#Public' } }

      it 'does not let anybody quote the post' do
        expect(subject).to eq 0
      end
    end

    context 'when only the author can quote the post' do
      let(:interaction_policy) { { 'canQuote' => { 'automaticApproval' => 'https://example.com/users/alice' } } }

      it 'does not let others quote it' do
        expect(subject).to eq 0
      end
    end

    context 'when anyone can quote the post automatically' do
      let(:interaction_policy) { { 'canQuote' => { 'automaticApproval' => ['https://www.w3.org/ns/activitystreams#Public'] } } }

      it 'parses it' do
        expect(subject).to eq public_flag << 16
      end
    end

    context 'when the public collection is given in compacted forms' do
      let(:interaction_policy) { { 'canQuote' => { 'automaticApproval' => 'as:Public', 'manualApproval' => 'Public' } } }

      it 'parses them' do
        expect(subject).to eq((public_flag << 16) | public_flag)
      end
    end

    context 'when followers and followed accounts can quote the post, and others with manual approval' do
      let(:interaction_policy) do
        {
          'canQuote' => {
            'automaticApproval' => ['https://example.com/users/alice/followers', { 'id' => 'https://example.com/users/alice/following' }, 'https://example.com/users/alice'],
            'manualApproval' => ['https://www.w3.org/ns/activitystreams#Public'],
          },
        }
      end

      it 'parses it' do
        expect(subject).to eq(((followers_flag | following_flag) << 16) | public_flag)
      end
    end

    context 'when other actors can quote the post' do
      let(:interaction_policy) { { 'canQuote' => { 'automaticApproval' => ['https://example.com/users/alice/followers', 'https://example.com/users/bob'] } } }

      it 'marks the policy as unsupported' do
        expect(subject).to eq((followers_flag | unsupported_flag) << 16)
      end
    end
  end
end
