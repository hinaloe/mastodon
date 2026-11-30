import api, { getLinks } from '../api';
import { importFetchedStatus, importFetchedStatuses } from './importer';
import { showAlertForError } from './alerts';

export const QUOTES_FETCH_REQUEST = 'QUOTES_FETCH_REQUEST';
export const QUOTES_FETCH_SUCCESS = 'QUOTES_FETCH_SUCCESS';
export const QUOTES_FETCH_FAIL    = 'QUOTES_FETCH_FAIL';

export const QUOTES_EXPAND_REQUEST = 'QUOTES_EXPAND_REQUEST';
export const QUOTES_EXPAND_SUCCESS = 'QUOTES_EXPAND_SUCCESS';
export const QUOTES_EXPAND_FAIL    = 'QUOTES_EXPAND_FAIL';

export const QUOTE_REVOKE_SUCCESS = 'QUOTE_REVOKE_SUCCESS';

// The posts quoting a post (GET /api/v1/statuses/:id/quotes), of which only
// one list is kept, as upstream does. The quoted post is fetched too when
// it is not known yet, to know who wrote it.
export function fetchQuotes(statusId) {
  return (dispatch, getState) => {
    dispatch({ type: QUOTES_FETCH_REQUEST, statusId });

    if (!getState().getIn(['statuses', statusId])) {
      api(getState).get(`/api/v1/statuses/${statusId}`).then(response => {
        dispatch(importFetchedStatus(response.data));
      }).catch(() => {});
    }

    api(getState).get(`/api/v1/statuses/${statusId}/quotes`).then(response => {
      const next = getLinks(response).refs.find(link => link.rel === 'next');
      dispatch(importFetchedStatuses(response.data));
      dispatch({ type: QUOTES_FETCH_SUCCESS, statusId, statuses: response.data, next: next ? next.uri : null });
    }).catch(error => {
      dispatch({ type: QUOTES_FETCH_FAIL, statusId, error });
    });
  };
};

export function expandQuotes(statusId) {
  return (dispatch, getState) => {
    const list = getState().getIn(['status_lists', 'quotes']);
    const url  = list.get('next');

    if (list.get('statusId') !== statusId || !url || list.get('isLoading')) {
      return;
    }

    dispatch({ type: QUOTES_EXPAND_REQUEST, statusId });

    api(getState).get(url).then(response => {
      const next = getLinks(response).refs.find(link => link.rel === 'next');
      dispatch(importFetchedStatuses(response.data));
      dispatch({ type: QUOTES_EXPAND_SUCCESS, statusId, statuses: response.data, next: next ? next.uri : null });
    }).catch(error => {
      dispatch({ type: QUOTES_EXPAND_FAIL, statusId, error });
    });
  };
};

// Removes a post of someone else from one's post it quotes
// (POST /api/v1/statuses/:quoted_id/quotes/:id/revoke)
export function revokeQuote(quotedStatusId, statusId) {
  return (dispatch, getState) => {
    api(getState).post(`/api/v1/statuses/${quotedStatusId}/quotes/${statusId}/revoke`).then(response => {
      // The quoting post is not returned when the viewer cannot see it
      if (response.data && response.data.id) {
        dispatch(importFetchedStatus(response.data));
      }

      dispatch({ type: QUOTE_REVOKE_SUCCESS, quotedStatusId, statusId });
    }).catch(error => {
      dispatch(showAlertForError(error));
    });
  };
};
