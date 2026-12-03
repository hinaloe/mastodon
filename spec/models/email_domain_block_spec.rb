require 'rails_helper'

RSpec.describe EmailDomainBlock, type: :model do
  describe 'validations' do
    it 'has a valid fabricator' do
      email_domain_block = Fabricate.build(:email_domain_block)
      expect(email_domain_block).to be_valid
    end
  end

  describe 'block?' do
    let(:input) { nil }

    context 'given an e-mail address' do
      let(:input) { 'nyarn@example.com' }

      it 'returns true if the domain is blocked' do
        Fabricate(:email_domain_block, domain: 'example.com')
        expect(EmailDomainBlock.block?(input)).to be true
      end

      it 'returns false if the domain is not blocked' do
        Fabricate(:email_domain_block, domain: 'other-example.com')
        expect(EmailDomainBlock.block?(input)).to be false
      end

      it 'returns false if only a subdomain of the domain is blocked' do
        Fabricate(:email_domain_block, domain: 'mail.example.com')
        expect(EmailDomainBlock.block?(input)).to be false
      end
    end

    context 'given an e-mail address on a subdomain' do
      let(:input) { 'nyarn@mail.example.com' }

      it 'returns true if the parent domain is blocked' do
        Fabricate(:email_domain_block, domain: 'example.com')
        expect(EmailDomainBlock.block?(input)).to be true
      end

      it 'returns true if a more distant parent domain is blocked' do
        Fabricate(:email_domain_block, domain: 'example.com')
        expect(EmailDomainBlock.block?('nyarn@a.b.mail.example.com')).to be true
      end

      it 'returns true if the subdomain itself is blocked' do
        Fabricate(:email_domain_block, domain: 'mail.example.com')
        expect(EmailDomainBlock.block?(input)).to be true
      end

      it 'returns false if a sibling subdomain is blocked' do
        Fabricate(:email_domain_block, domain: 'smtp.example.com')
        expect(EmailDomainBlock.block?(input)).to be false
      end

      it 'returns false if a domain merely ending with the same characters is blocked' do
        Fabricate(:email_domain_block, domain: 'ample.com')
        expect(EmailDomainBlock.block?(input)).to be false
      end

      it 'matches regardless of case' do
        Fabricate(:email_domain_block, domain: 'example.com')
        expect(EmailDomainBlock.block?('nyarn@MAIL.Example.COM')).to be true
      end

      it 'matches with a trailing dot' do
        Fabricate(:email_domain_block, domain: 'example.com')
        expect(EmailDomainBlock.block?('nyarn@mail.example.com.')).to be true
      end

      it 'records the attempt on every matching block' do
        parent = Fabricate(:email_domain_block, domain: 'example.com')
        child  = Fabricate(:email_domain_block, domain: 'mail.example.com')

        expect(EmailDomainBlock.block?(input, attempt_ip: IPAddr.new('100.100.100.100'))).to be true
        expect(parent.history.get(Time.now.utc).uses).to eq 1
        expect(child.history.get(Time.now.utc).uses).to eq 1
      end
    end

    context 'given an internationalized domain' do
      before { Fabricate(:email_domain_block, domain: 'bücher.example') }

      it 'returns true for a subdomain in Unicode' do
        expect(EmailDomainBlock.block?('nyarn@mail.bücher.example')).to be true
      end

      it 'returns true for a subdomain in Punycode' do
        expect(EmailDomainBlock.block?('nyarn@mail.xn--bcher-kva.example')).to be true
      end
    end

    context 'given an array of domains' do
      let(:input) { %w(foo.com mail.foo.com) }

      it 'returns true if the domain is blocked' do
        Fabricate(:email_domain_block, domain: 'mail.foo.com')
        expect(EmailDomainBlock.block?(input)).to be true
      end

      it 'returns true if a parent of one of the domains is blocked' do
        Fabricate(:email_domain_block, domain: 'foo.com')
        expect(EmailDomainBlock.block?(%w(mx1.foo.com mx2.bar.com))).to be true
      end

      it 'returns false if none of the domains or their parents is blocked' do
        Fabricate(:email_domain_block, domain: 'mail.foo.com')
        expect(EmailDomainBlock.block?(%w(mx1.foo.com mx2.bar.com))).to be false
      end
    end

    context 'given an invalid domain' do
      it 'returns true' do
        expect(EmailDomainBlock.block?('nyarn@exa mple.com')).to be true
      end
    end

    context 'given nothing' do
      it 'returns false' do
        expect(EmailDomainBlock.block?([])).to be false
      end
    end
  end

  describe '.domain_variants' do
    it 'returns the domain and each of its parent domains' do
      expect(EmailDomainBlock.domain_variants('a.mail.example.com')).to eq %w(a.mail.example.com mail.example.com example.com com)
    end
  end
end
