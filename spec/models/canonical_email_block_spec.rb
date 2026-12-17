require 'rails_helper'

RSpec.describe CanonicalEmailBlock, type: :model do
  describe '#email=' do
    let(:target_hash) { '973dfe463ec85785f5f95af5ba3906eedb2d931c24e69824a89ea65dba4e813b' }

    it 'sets canonical_email_hash' do
      subject.email = 'test@example.com'
      expect(subject.canonical_email_hash).to eq target_hash
    end

    it 'sets the same hash even with dot permutations' do
      subject.email = 't.e.s.t@example.com'
      expect(subject.canonical_email_hash).to eq target_hash
    end

    it 'sets the same hash even with extensions' do
      subject.email = 'test+mastodon1@example.com'
      expect(subject.canonical_email_hash).to eq target_hash
    end

    it 'sets the same hash with different casing' do
      subject.email = 'Test@EXAMPLE.com'
      expect(subject.canonical_email_hash).to eq target_hash
    end
  end

  describe '.block?' do
    let!(:canonical_email_block) { Fabricate(:canonical_email_block, email: 'foo@bar.com') }

    it 'returns true for the same email' do
      expect(described_class.block?('foo@bar.com')).to be true
    end

    it 'returns true for the same email with dots' do
      expect(described_class.block?('f.oo@bar.com')).to be true
    end

    it 'returns true for the same email with extensions' do
      expect(described_class.block?('foo+spam@bar.com')).to be true
    end

    it 'returns false for different email' do
      expect(described_class.block?('hoge@bar.com')).to be false
    end

    # GHSA-w3cq-4mh9-vh4c
    it 'returns true for equivalent spellings of the domain' do
      expect(described_class.block?('foo@BAR.com.')).to be true
      expect(described_class.block?('foo@ｂａｒ.com')).to be true
      expect(described_class.block?('foo@%62ar.com')).to be true
      expect(described_class.block?('foo@%42ar.com')).to be true
    end

    it 'returns true for internationalized domains in either form' do
      Fabricate(:canonical_email_block, email: 'foo@bär.example')

      expect(described_class.block?('foo@BÄR.example')).to be true
      expect(described_class.block?('foo@xn--br-via.example')).to be true
    end

    it 'still matches blocks created before domains were normalized' do
      legacy_hash = Digest::SHA2.new(256).hexdigest('foo@bär.example')
      Fabricate(:canonical_email_block).update_column(:canonical_email_hash, legacy_hash)

      expect(described_class.block?('foo@bär.example')).to be true
      expect(described_class.block?('f.oo+x@BÄR.example')).to be true
      expect(described_class.find_blocks('foo@bär.example').pluck(:canonical_email_hash)).to include legacy_hash
    end

    it 'does not raise for addresses whose domain is not a valid host' do
      expect(described_class.block?('foo@bar com')).to be false
      expect(described_class.block?('foo@bar@baz')).to be false
      expect(described_class.block?('foo')).to be false
    end
  end
end
