import { fromJS } from 'immutable';
import { getQuoteDisplayState, isQuotedStatusDisplayed } from '../quotes';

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
