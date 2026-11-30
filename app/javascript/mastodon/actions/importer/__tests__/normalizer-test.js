import { fromJS } from 'immutable';
import { normalizeStatus, stripQuoteFallback } from '../normalizer';

const quotePost = (attributes = {}) => ({
  id: '2',
  account: { id: '1' },
  content: '<p class="quote-inline">RE: <a href="https://example.org/@bob/1">example.org/@bob/1</a></p><p>Indeed</p>',
  spoiler_text: '',
  sensitive: false,
  emojis: [],
  media_attachments: [],
  url: 'https://example.com/@alice/2',
  quote: {
    state: 'accepted',
    quoted_status: { id: '1', content: '<p>Hello</p>' },
  },
  ...attributes,
});

describe('stripQuoteFallback', () => {
  it('removes the fallback paragraph', () => {
    expect(stripQuoteFallback('<p class="quote-inline">RE: <a href="x">x</a></p><p>Indeed</p>')).toEqual('<p>Indeed</p>');
  });

  it('keeps contents without fallback paragraph as is', () => {
    expect(stripQuoteFallback('<p>Indeed</p>')).toEqual('<p>Indeed</p>');
  });
});

describe('normalizeStatus', () => {
  it('keeps only the id of the quoted post', () => {
    expect(normalizeStatus(quotePost()).quote).toEqual({ state: 'accepted', quoted_status: '1' });
  });

  it('reads the id of a shallow quoted post', () => {
    expect(normalizeStatus(quotePost({ quote: { state: 'accepted', quoted_status_id: '1' } })).quote).toEqual({ state: 'accepted', quoted_status: '1' });
  });

  it('removes the fallback paragraph of quote posts', () => {
    expect(normalizeStatus(quotePost()).contentHtml).toEqual('<p>Indeed</p>');
  });

  it('keeps the fallback paragraph of quote posts pending approval', () => {
    expect(normalizeStatus(quotePost({ quote: { state: 'pending', quoted_status: null } })).contentHtml).toContain('quote-inline');
  });

  it('keeps the fallback paragraph of revoked quotes', () => {
    expect(normalizeStatus(quotePost({ quote: { state: 'revoked', quoted_status: null } })).contentHtml).toContain('quote-inline');
  });

  it('removes the fallback paragraph of quoted posts hidden behind a notice', () => {
    expect(normalizeStatus(quotePost({ quote: { state: 'muted_account', quoted_status: { id: '1' } } })).contentHtml).toEqual('<p>Indeed</p>');
  });

  it('removes the fallback paragraph once a pending quote is accepted', () => {
    const old = fromJS(normalizeStatus(quotePost({ quote: { state: 'pending', quoted_status: null } })));

    expect(normalizeStatus(quotePost(), old).contentHtml).toEqual('<p>Indeed</p>');
  });

  it('restores the fallback paragraph once a quote is revoked', () => {
    const old = fromJS(normalizeStatus(quotePost()));

    expect(normalizeStatus(quotePost({ quote: { state: 'revoked', quoted_status: null } }), old).contentHtml).toContain('quote-inline');
  });

  it('keeps the fallback paragraph of posts without quote', () => {
    expect(normalizeStatus(quotePost({ quote: null })).contentHtml).toContain('quote-inline');
  });

  it('removes the fallback paragraph once a quote appears', () => {
    const old = fromJS(normalizeStatus(quotePost({ quote: null })));

    expect(normalizeStatus(quotePost(), old).contentHtml).toEqual('<p>Indeed</p>');
  });
});
