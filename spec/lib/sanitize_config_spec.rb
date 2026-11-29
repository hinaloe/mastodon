# frozen_string_literal: true

require 'rails_helper'

describe Sanitize::Config do
  describe '::MASTODON_STRICT' do
    subject { Sanitize::Config::MASTODON_STRICT }

    it 'converts h1 to p strong' do
      expect(Sanitize.fragment('<h1>Foo</h1>', subject)).to eq '<p><strong>Foo</strong></p>'
    end

    it 'keeps ul' do
      expect(Sanitize.fragment('<p>Check out:</p><ul><li>Foo</li><li>Bar</li></ul>', subject)).to eq '<p>Check out:</p><ul><li>Foo</li><li>Bar</li></ul>'
    end

    it 'keeps start and reversed attributes of ol' do
      expect(Sanitize.fragment('<p>Check out:</p><ol start="3" reversed=""><li>Foo</li><li>Bar</li></ol>', subject)).to eq '<p>Check out:</p><ol start="3" reversed=""><li>Foo</li><li>Bar</li></ol>'
    end

    it 'keeps formatting elements' do
      expect(Sanitize.fragment('<p><b>bold</b> <i>italic</i> <del>gone</del> <code>x = 1</code></p><blockquote><p>quote</p></blockquote><pre>a  b</pre>', subject)).to eq '<p><b>bold</b> <i>italic</i> <del>gone</del> <code>x = 1</code></p><blockquote><p>quote</p></blockquote><pre>a  b</pre>'
    end

    it 'keeps links in lists' do
      expect(Sanitize.fragment('<p>Check out:</p><ul><li><a href="https://joinmastodon.org" rel="nofollow noopener noreferrer" target="_blank">joinmastodon.org</a></li><li>Bar</li></ul>', subject)).to eq '<p>Check out:</p><ul><li><a href="https://joinmastodon.org" rel="nofollow noopener noreferrer" target="_blank">joinmastodon.org</a></li><li>Bar</li></ul>'
    end

    it 'keeps the class of the fallback paragraph of quote posts' do
      expect(Sanitize.fragment('<p class="quote-inline">RE: <a href="https://example.org/@bob/1">example.org/@bob/1</a></p><p class="foo">x</p>', subject)).to eq '<p class="quote-inline">RE: <a href="https://example.org/@bob/1" rel="nofollow noopener noreferrer" target="_blank">example.org/@bob/1</a></p><p class="">x</p>'
    end

    it 'removes attributes other than the allowed ones' do
      expect(Sanitize.fragment('<pre style="color: red" onclick="alert(1)">x</pre><code class="foo">y</code>', subject)).to eq '<pre>x</pre><code>y</code>'
    end

    it 'removes a without href' do
      expect(Sanitize.fragment('<a>Test</a>', subject)).to eq 'Test'
    end

    it 'removes a without href and only keeps text content' do
      expect(Sanitize.fragment('<a><span class="invisible">foo&amp;</span><span>Test</span></a>', subject)).to eq 'foo&amp;Test'
    end

    it 'removes a with unsupported scheme in href' do
      expect(Sanitize.fragment('<a href="foo://bar">Test</a>', subject)).to eq 'Test'
    end

    it 'does not re-interpret HTML when removing unsupported links' do
      expect(Sanitize.fragment('<a href="foo://bar">Test&lt;a href="https://example.com"&gt;test&lt;/a&gt;</a>', subject)).to eq 'Test&lt;a href="https://example.com"&gt;test&lt;/a&gt;'
    end

    it 'keeps a with href' do
      expect(Sanitize.fragment('<a href="http://example.com">Test</a>', subject)).to eq '<a href="http://example.com" rel="nofollow noopener noreferrer" target="_blank">Test</a>'
    end
  end
end
