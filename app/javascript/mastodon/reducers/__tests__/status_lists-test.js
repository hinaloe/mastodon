import { fromJS } from 'immutable';
import reducer from '../status_lists';
import statusesReducer from '../statuses';
import {
  QUOTES_FETCH_REQUEST,
  QUOTES_FETCH_SUCCESS,
  QUOTES_EXPAND_SUCCESS,
  QUOTE_REVOKE_SUCCESS,
} from '../../actions/quotes';

// react-intl cannot be loaded by this version of Jest, and only its message
// descriptors are needed here
jest.mock('react-intl', () => ({ defineMessages: messages => messages }));

describe('status_lists reducer, with quotes', () => {
  const fetched = () => {
    let state = reducer(undefined, { type: QUOTES_FETCH_REQUEST, statusId: '1' });
    return reducer(state, { type: QUOTES_FETCH_SUCCESS, statusId: '1', statuses: [{ id: '2' }, { id: '3' }], next: 'https://example.com/next' });
  };

  it('lists the quotes of a post', () => {
    const state = fetched();

    expect(state.getIn(['quotes', 'statusId'])).toEqual('1');
    expect(state.getIn(['quotes', 'items']).toJS()).toEqual(['2', '3']);
    expect(state.getIn(['quotes', 'next'])).toEqual('https://example.com/next');
    expect(state.getIn(['quotes', 'isLoading'])).toBe(false);
  });

  it('starts over for another post', () => {
    const state = reducer(fetched(), { type: QUOTES_FETCH_REQUEST, statusId: '4' });

    expect(state.getIn(['quotes', 'statusId'])).toEqual('4');
    expect(state.getIn(['quotes', 'items']).size).toEqual(0);
  });

  it('ignores pages of the quotes of another post', () => {
    const state = reducer(fetched(), { type: QUOTES_EXPAND_SUCCESS, statusId: '4', statuses: [{ id: '5' }], next: null });

    expect(state.getIn(['quotes', 'items']).toJS()).toEqual(['2', '3']);
  });

  it('removes revoked quotes from the list', () => {
    const state = reducer(fetched(), { type: QUOTE_REVOKE_SUCCESS, quotedStatusId: '1', statusId: '2' });

    expect(state.getIn(['quotes', 'items']).toJS()).toEqual(['3']);
  });
});

describe('statuses reducer, with revoked quotes', () => {
  it('marks the quote as revoked and uncounts it', () => {
    const state = statusesReducer(fromJS({
      '1': { id: '1', quotes_count: 2 },
      '2': { id: '2', quote: { state: 'accepted', quoted_status: '1' } },
    }), { type: QUOTE_REVOKE_SUCCESS, quotedStatusId: '1', statusId: '2' });

    expect(state.getIn(['2', 'quote', 'state'])).toEqual('revoked');
    expect(state.getIn(['1', 'quotes_count'])).toEqual(1);
  });
});
