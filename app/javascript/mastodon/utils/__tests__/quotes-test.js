import { fromJS } from 'immutable';
import { getQuoteDisplayState, getQuotePermission, isQuoteAllowed, isQuotedStatusDisplayed } from '../quotes';

const quotedStatus = fromJS({ id: '1', account: '10', search_index: 'hello cats' });
const account = fromJS({ id: '10', acct: 'bob@example.org' });

const displayState = (state, options = {}) => getQuoteDisplayState(state, { quotedStatus, account, me: '20', ...options });

describe('getQuoteDisplayState', () => {
  it('keeps accepted quotes as such', () => {
    expect(displayState('accepted')).toEqual('accepted');
  });

  it('keeps the other states given by the server', () => {
    expect(displayState('pending', { relationship: fromJS({ blocking: true }) })).toEqual('pending');
    expect(displayState('muted_account')).toEqual('muted_account');
  });

  it('hides quoted posts of authors who block the viewer', () => {
    expect(displayState('accepted', { relationship: fromJS({ blocked_by: true, muting: true }) })).toEqual('unauthorized');
  });

  it('hides quoted posts of blocked domains', () => {
    expect(displayState('accepted', { relationship: fromJS({ domain_blocking: true, blocking: true }) })).toEqual('blocked_domain');
  });

  it('hides quoted posts of blocked accounts', () => {
    expect(displayState('accepted', { relationship: fromJS({ blocking: true, muting: true }) })).toEqual('blocked_account');
  });

  it('hides quoted posts of muted accounts', () => {
    expect(displayState('accepted', { relationship: fromJS({ muting: true }) })).toEqual('muted_account');
  });

  it('shows quoted posts of other accounts', () => {
    expect(displayState('accepted', { relationship: fromJS({ following: true }) })).toEqual('accepted');
  });

  it('hides quoted posts matching a filter on demand', () => {
    expect(displayState('accepted', { filtersRegex: [null, /cats/i] })).toEqual('filtered');
  });

  it('hides quoted posts matching an irreversible filter', () => {
    expect(displayState('accepted', { filtersRegex: [/cats/i, /cats/i] })).toEqual('filtered_hidden');
  });

  it('shows quoted posts not matching any filter', () => {
    expect(displayState('accepted', { filtersRegex: [null, /dogs/i] })).toEqual('accepted');
  });

  it('ignores filters without context', () => {
    expect(displayState('accepted', { filtersRegex: fromJS([]) })).toEqual('accepted');
  });

  it('never hides quoted posts of the viewer', () => {
    expect(displayState('accepted', { me: '10', relationship: fromJS({ muting: true }), filtersRegex: [/cats/i, /cats/i] })).toEqual('accepted');
  });
});

describe('isQuotedStatusDisplayed', () => {
  it('is true for quoted posts shown, even behind a notice', () => {
    expect(isQuotedStatusDisplayed({ state: 'accepted', quoted_status: '1' })).toBe(true);
    expect(isQuotedStatusDisplayed({ state: 'blocked_account', quoted_status: '1' })).toBe(true);
  });

  it('is false for quoted posts not shown', () => {
    expect(isQuotedStatusDisplayed(null)).toBe(false);
    expect(isQuotedStatusDisplayed({ state: 'pending', quoted_status: null })).toBe(false);
    expect(isQuotedStatusDisplayed({ state: 'revoked', quoted_status: null })).toBe(false);
    expect(isQuotedStatusDisplayed({ state: 'accepted', quoted_status: null })).toBe(false);
  });
});

describe('getQuotePermission', () => {
  const makeStatus = (attributes = {}) => fromJS({
    id: '1',
    visibility: 'public',
    account: { id: '10' },
    quote_approval: { automatic: ['public'], manual: [], current_user: 'automatic' },
    ...attributes,
  });

  it('denies anonymous viewers', () => {
    expect(getQuotePermission(makeStatus(), {})).toEqual('denied');
  });

  it('follows what the server said the viewer can do', () => {
    expect(getQuotePermission(makeStatus(), { me: '20' })).toEqual('automatic');
    expect(getQuotePermission(makeStatus({ quote_approval: { automatic: [], manual: ['public'], current_user: 'manual' } }), { me: '20' })).toEqual('manual');
  });

  it('does not let followers-only and direct posts of others be quoted', () => {
    expect(getQuotePermission(makeStatus({ visibility: 'private' }), { me: '20' })).toEqual('private');
    expect(getQuotePermission(makeStatus({ visibility: 'direct' }), { me: '20' })).toEqual('private');
  });

  it('lets authors quote their own followers-only posts', () => {
    expect(getQuotePermission(makeStatus({ visibility: 'private', account: { id: '20' } }), { me: '20' })).toEqual('automatic');
  });

  it('lets the viewer try when a post anyone can quote was rendered without a viewer', () => {
    const status = makeStatus({ quote_approval: { automatic: ['public'], manual: [], current_user: 'denied' } });

    expect(getQuotePermission(status, { me: '20' })).toEqual('unknown');
    expect(isQuoteAllowed(getQuotePermission(status, { me: '20' }))).toBe(true);
  });

  it('only lets followers try when followers can quote the post', () => {
    const status = makeStatus({ quote_approval: { automatic: ['followers'], manual: [], current_user: 'denied' } });

    expect(getQuotePermission(status, { me: '20', relationship: fromJS({ following: false }) })).toEqual('followers');
    expect(getQuotePermission(status, { me: '20', relationship: fromJS({ following: true }) })).toEqual('unknown');
  });

  it('lets the viewer try when it is not known whether they follow the author', () => {
    const status = makeStatus({ quote_approval: { automatic: ['followers'], manual: [], current_user: 'denied' } });

    expect(getQuotePermission(status, { me: '20' })).toEqual('unknown');
  });

  it('denies posts nobody else can quote', () => {
    const status = makeStatus({ quote_approval: { automatic: [], manual: [], current_user: 'denied' } });

    expect(getQuotePermission(status, { me: '20' })).toEqual('denied');
    expect(isQuoteAllowed(getQuotePermission(status, { me: '20' }))).toBe(false);
  });
});
