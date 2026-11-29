import React from 'react';
import { Provider } from 'react-redux';
import { render, fireEvent } from '@testing-library/react';
import { fromJS } from 'immutable';
import QuotedStatus, { resetRequestedQuotes } from '../quoted_status';

// react-intl cannot be loaded in this test environment, and only the
// default messages matter here
jest.mock('react-intl', () => ({
  // eslint-disable-next-line react/prop-types
  FormattedMessage: ({ defaultMessage, values = {} }) => defaultMessage.replace(/\{(\w+)\}/g, (_, key) => values[key]),
}));

const makeStore = state => ({
  getState: () => state,
  subscribe: () => () => {},
  dispatch: jest.fn(),
});

const renderQuote = (store, quote) => render(
  <Provider store={store}>
    <QuotedStatus quote={fromJS(quote)} />
  </Provider>,
);

const baseState = {
  statuses: {},
  accounts: {},
  relationships: {},
  filters: [],
};

describe('<QuotedStatus />', () => {
  beforeEach(() => {
    resetRequestedQuotes();
  });

  it('fetches a missing quoted post only once', () => {
    const store = makeStore(fromJS(baseState));

    renderQuote(store, { state: 'accepted', quoted_status: '1' }).unmount();
    renderQuote(store, { state: 'accepted', quoted_status: '1' }).unmount();

    expect(store.dispatch).toHaveBeenCalledTimes(1);
  });

  it('does not fetch quoted posts which cannot be shown', () => {
    const store = makeStore(fromJS(baseState));

    renderQuote(store, { state: 'revoked', quoted_status: '1' });

    expect(store.dispatch).not.toHaveBeenCalled();
  });

  it('shows the quoted post', () => {
    const store = makeStore(fromJS({
      ...baseState,
      statuses: { 1: { id: '1', account: '10', spoiler_text: '', contentHtml: '<p>Hello cats</p>', search_index: 'hello cats', media_attachments: [] } },
      accounts: { 10: { id: '10', acct: 'bob@example.org', display_name_html: 'Bob' } },
    }));

    const { container } = renderQuote(store, { state: 'accepted', quoted_status: '1' });

    expect(container.textContent).toContain('Hello cats');
  });

  it('hides the quoted post of a muted account', () => {
    const store = makeStore(fromJS({
      ...baseState,
      statuses: { 1: { id: '1', account: '10', spoiler_text: '', contentHtml: '<p>Hello cats</p>', search_index: 'hello cats', media_attachments: [] } },
      accounts: { 10: { id: '10', acct: 'bob@example.org', display_name_html: 'Bob' } },
      relationships: { 10: { id: '10', muting: true } },
    }));

    const { container } = renderQuote(store, { state: 'accepted', quoted_status: '1' });

    expect(container.textContent).not.toContain('Hello cats');
    expect(container.textContent).toContain('muted @bob@example.org');
  });

  it('explains why a quote is pending on demand', () => {
    const store = makeStore(fromJS(baseState));
    const { getByText, queryByText } = renderQuote(store, { state: 'pending', quoted_status: '1' });

    expect(getByText(/Post pending/)).toBeTruthy();
    expect(queryByText(/control whether someone can quote you/)).toBeNull();

    fireEvent.click(getByText('Learn more'));

    expect(getByText(/control whether someone can quote you/)).toBeTruthy();
  });
});
