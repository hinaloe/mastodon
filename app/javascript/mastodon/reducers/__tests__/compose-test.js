import { fromJS } from 'immutable';

// react-intl cannot be loaded by this version of Jest, and only its message
// descriptors are needed here
jest.mock('react-intl', () => ({ defineMessages: messages => messages }));
import reducer from '../compose';
import {
  COMPOSE_QUOTE,
  COMPOSE_QUOTE_CANCEL,
  COMPOSE_QUOTE_POLICY_CHANGE,
  COMPOSE_REPLY,
  COMPOSE_RESET,
  COMPOSE_SET_STATUS,
  COMPOSE_VISIBILITY_CHANGE,
} from '../../actions/compose';
import { STORE_HYDRATE } from '../../actions/store';
import { TIMELINE_DELETE } from '../../actions/timelines';

const hydrated = () => reducer(undefined, {
  type: STORE_HYDRATE,
  state: fromJS({ compose: { default_privacy: 'public', default_quote_policy: 'followers' } }),
});

const status = (attributes = {}) => fromJS({
  id: '1',
  visibility: 'public',
  spoiler_text: '',
  account: { id: '10', acct: 'bob' },
  mentions: [],
  ...attributes,
});

describe('compose reducer, with quotes', () => {
  it('uses the default quote policy of the user', () => {
    expect(hydrated().get('quote_policy')).toEqual('followers');
  });

  it('attaches the quoted post', () => {
    const state = reducer(hydrated(), { type: COMPOSE_QUOTE, status: status() });

    expect(state.get('quoted_status_id')).toEqual('1');
    expect(state.get('privacy')).toEqual('public');
    expect(state.get('spoiler')).toBe(false);
  });

  it('keeps the content warning of the quoted post', () => {
    const state = reducer(hydrated(), { type: COMPOSE_QUOTE, status: status({ spoiler_text: 'cats' }) });

    expect(state.get('spoiler')).toBe(true);
    expect(state.get('spoiler_text')).toEqual('cats');
  });

  it('makes quotes of followers-only posts followers-only', () => {
    const state = reducer(hydrated(), { type: COMPOSE_QUOTE, status: status({ visibility: 'private' }) });

    expect(state.get('privacy')).toEqual('private');
  });

  it('removes the quote', () => {
    let state = reducer(hydrated(), { type: COMPOSE_QUOTE, status: status() });
    state = reducer(state, { type: COMPOSE_QUOTE_CANCEL });

    expect(state.get('quoted_status_id')).toBeNull();
  });

  it('removes the quote when the quoted post is deleted', () => {
    let state = reducer(hydrated(), { type: COMPOSE_QUOTE, status: status() });
    state = reducer(state, { type: TIMELINE_DELETE, id: '1', references: [] });

    expect(state.get('quoted_status_id')).toBeNull();
  });

  it('removes the quote and restores the default policy when the post is reset', () => {
    let state = reducer(hydrated(), { type: COMPOSE_QUOTE, status: status() });
    state = reducer(state, { type: COMPOSE_QUOTE_POLICY_CHANGE, value: 'nobody' });
    expect(state.get('quote_policy')).toEqual('nobody');

    state = reducer(state, { type: COMPOSE_RESET });

    expect(state.get('quoted_status_id')).toBeNull();
    expect(state.get('quote_policy')).toEqual('followers');
  });

  it('does not quote in replies, as upstream', () => {
    let state = reducer(hydrated(), { type: COMPOSE_QUOTE, status: status() });
    state = reducer(state, { type: COMPOSE_REPLY, status: status({ id: '2' }) });

    expect(state.get('quoted_status_id')).toBeNull();
  });

  it('keeps the quote when changing the visibility', () => {
    let state = reducer(hydrated(), { type: COMPOSE_QUOTE, status: status() });
    state = reducer(state, { type: COMPOSE_VISIBILITY_CHANGE, value: 'unlisted' });

    expect(state.get('quoted_status_id')).toEqual('1');
  });

  it('shows the quote and the policy of an edited post', () => {
    const edited = status({
      id: '3',
      account: '20',
      media_attachments: [],
      sensitive: false,
      language: 'en',
      quote: { state: 'accepted', quoted_status: '1' },
      quote_approval: { automatic: ['public'], manual: [], current_user: 'automatic' },
    });

    const state = reducer(hydrated(), { type: COMPOSE_SET_STATUS, status: edited, text: 'hello', spoiler_text: '' });

    expect(state.get('id')).toEqual('3');
    expect(state.get('quoted_status_id')).toEqual('1');
    expect(state.get('quote_policy')).toEqual('public');
  });

  it('shows edited posts nobody else can quote as such', () => {
    const edited = status({ id: '3', media_attachments: [], quote_approval: { automatic: [], manual: [], current_user: 'automatic' } });

    const state = reducer(hydrated(), { type: COMPOSE_SET_STATUS, status: edited, text: 'hello', spoiler_text: '' });

    expect(state.get('quoted_status_id')).toBeNull();
    expect(state.get('quote_policy')).toEqual('nobody');
  });
});
