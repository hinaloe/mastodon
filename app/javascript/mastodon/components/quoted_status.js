import React from 'react';
import PropTypes from 'prop-types';
import ImmutablePropTypes from 'react-immutable-proptypes';
import ImmutablePureComponent from 'react-immutable-pure-component';
import { connect } from 'react-redux';
import { FormattedMessage } from 'react-intl';
import api from 'mastodon/api';
import { importFetchedStatus } from 'mastodon/actions/importer';
import { fetchRelationships } from 'mastodon/actions/accounts';
import { me } from 'mastodon/initial_state';
import { getFiltersRegex } from 'mastodon/selectors';
import { DISPLAYABLE_QUOTE_STATES, getQuoteDisplayState } from 'mastodon/utils/quotes';
import Avatar from './avatar';
import DisplayName from './display_name';
import Icon from './icon';

// Quoted posts and relationships requested so far, so that each is fetched
// at most once, however many times quotes are mounted
const requestedStatusIds = new Set();
const requestedRelationshipIds = new Set();

export const resetRequestedQuotes = () => {
  requestedStatusIds.clear();
  requestedRelationshipIds.clear();
};

const mapStateToProps = (state, { quote, contextType }) => {
  const quotedStatus = state.getIn(['statuses', quote.get('quoted_status')], null);
  const account = quotedStatus ? state.getIn(['accounts', quotedStatus.get('account')], null) : null;

  return {
    quotedStatus,
    account,
    relationship: account ? state.getIn(['relationships', account.get('id')], null) : null,
    filtersRegex: getFiltersRegex(state, { contextType }),
  };
};

const mapDispatchToProps = dispatch => ({
  // Posts quoted by quoted posts are not embedded in API responses, so they
  // may have to be fetched when such a quoted post is opened
  onFetch (id) {
    if (requestedStatusIds.has(id)) {
      return;
    }

    requestedStatusIds.add(id);

    dispatch((_, getState) => api(getState).get(`/api/v1/statuses/${id}`).then(response => {
      dispatch(importFetchedStatus(response.data));
    }).catch(() => {}));
  },

  // Public and hashtag streams are rendered for everyone, so quoted posts
  // of accounts the viewer blocks or mutes can only be hidden here
  onFetchRelationship (accountId) {
    if (requestedRelationshipIds.has(accountId)) {
      return;
    }

    requestedRelationshipIds.add(accountId);
    dispatch(fetchRelationships([accountId]));
  },
});

// Shows the post quoted by a status (FEP-044f) as a compact card, or why it
// is not shown
export default @connect(mapStateToProps, mapDispatchToProps)
class QuotedStatus extends ImmutablePureComponent {

  static contextTypes = {
    router: PropTypes.object,
  };

  static propTypes = {
    quote: ImmutablePropTypes.map.isRequired,
    contextType: PropTypes.string,
    quotedStatus: ImmutablePropTypes.map,
    account: ImmutablePropTypes.map,
    relationship: ImmutablePropTypes.map,
    filtersRegex: PropTypes.oneOfType([PropTypes.array, ImmutablePropTypes.list]),
    onFetch: PropTypes.func.isRequired,
    onFetchRelationship: PropTypes.func.isRequired,
  };

  state = {
    revealed: false,
    showPendingInfo: false,
  };

  componentDidMount () {
    this._fetchIfMissing();
  }

  componentDidUpdate () {
    this._fetchIfMissing();
  }

  _fetchIfMissing () {
    const { quote, quotedStatus, account, relationship, onFetch, onFetchRelationship } = this.props;
    const id = quote.get('quoted_status');

    if (id && !quotedStatus && DISPLAYABLE_QUOTE_STATES.includes(quote.get('state'))) {
      onFetch(id);
    }

    if (me && account && !relationship && account.get('id') !== me && quote.get('state') === 'accepted') {
      onFetchRelationship(account.get('id'));
    }
  }

  handleClick = e => {
    // Let links within the quoted post work as usual
    if (e.target.closest && e.target.closest('a')) {
      e.stopPropagation();
      return;
    }

    e.preventDefault();
    e.stopPropagation();
    this._open();
  }

  handleKeyDown = e => {
    if (e.key === 'Enter') {
      e.preventDefault();
      e.stopPropagation();
      this._open();
    }
  }

  handlePendingInfoToggle = e => {
    e.stopPropagation();
    this.setState(({ showPendingInfo }) => ({ showPendingInfo: !showPendingInfo }));
  }

  handleReveal = e => {
    e.stopPropagation();
    this.setState({ revealed: true });
  }

  _open () {
    const { router } = this.context;
    const { quotedStatus, account } = this.props;

    if (!router || !quotedStatus || !account) {
      return;
    }

    router.history.push(`/@${account.get('acct')}/${quotedStatus.get('id')}`);
  }

  renderPlaceholder (message, action = null) {
    return (
      <div className='status__quote status__quote--unavailable'>
        <Icon id='quote-right' fixedWidth />
        {' '}
        {message}
        {action}
      </div>
    );
  }

  // Pending quotes explain why they are pending on demand, as the popout of
  // upstream does
  renderPending () {
    const { showPendingInfo } = this.state;

    const action = (
      <button className='status__quote__reveal' onClick={this.handlePendingInfoToggle} aria-expanded={showPendingInfo}>
        <FormattedMessage id='learn_more_link.learn_more' defaultMessage='Learn more' />
      </button>
    );

    return (
      <div className='status__quote status__quote--unavailable'>
        <Icon id='quote-right' fixedWidth />
        {' '}
        <FormattedMessage id='status.quote_error.pending_approval' defaultMessage='Post pending' />
        {action}

        {showPendingInfo && (
          <p className='status__quote__info'>
            <FormattedMessage id='status.quote_error.pending_approval_popout.body' defaultMessage="On Mastodon, you can control whether someone can quote you. This post is pending while we're getting the original author's approval." />
          </p>
        )}
      </div>
    );
  }

  render () {
    const { quote, quotedStatus, account, relationship, filtersRegex } = this.props;
    const state = getQuoteDisplayState(quote.get('state'), { quotedStatus, account, relationship, filtersRegex, me });
    const filteredMessage = <FormattedMessage id='status.quote_error.filtered' defaultMessage='This post is hidden by one of your filters.' />;

    if (state === 'pending') {
      return this.renderPending();
    } else if (state === 'revoked') {
      return this.renderPlaceholder(<FormattedMessage id='status.quote_error.revoked' defaultMessage='Post removed by author' />);
    } else if (state === 'filtered_hidden') {
      return this.renderPlaceholder(filteredMessage);
    } else if (!quotedStatus || !account || !(DISPLAYABLE_QUOTE_STATES.includes(state) || state === 'filtered')) {
      return this.renderPlaceholder(<FormattedMessage id='status.quote_error.not_available' defaultMessage='Post unavailable' />);
    }

    if (state !== 'accepted' && !this.state.revealed) {
      const action = (
        <button className='status__quote__reveal' onClick={this.handleReveal}>
          <FormattedMessage id='status.quote_error.reveal' defaultMessage='Show anyway' />
        </button>
      );

      switch (state) {
      case 'filtered':
        return this.renderPlaceholder(filteredMessage, action);
      case 'blocked_account':
        return this.renderPlaceholder(<FormattedMessage id='status.quote_error.blocked_account_hint.title' defaultMessage="This post is hidden because you've blocked @{name}." values={{ name: account.get('acct') }} />, action);
      case 'blocked_domain':
        return this.renderPlaceholder(<FormattedMessage id='status.quote_error.blocked_domain_hint.title' defaultMessage="This post is hidden because you've blocked {domain}." values={{ domain: account.get('acct').split('@')[1] }} />, action);
      default:
        return this.renderPlaceholder(<FormattedMessage id='status.quote_error.muted_account_hint.title' defaultMessage="This post is hidden because you've muted @{name}." values={{ name: account.get('acct') }} />, action);
      }
    }

    const spoilerText = quotedStatus.get('spoiler_text');
    const mediaCount  = quotedStatus.get('media_attachments').size;

    return (
      <div className='status__quote' role='link' tabIndex='0' onClick={this.handleClick} onKeyDown={this.handleKeyDown}>
        <div className='status__quote__header'>
          <Avatar account={account} size={18} />
          <DisplayName account={account} />
        </div>

        {spoilerText.length > 0 ? (
          <div className='status__quote__spoiler'>
            <Icon id='exclamation-triangle' fixedWidth />
            {' '}
            <span dangerouslySetInnerHTML={{ __html: quotedStatus.get('spoilerHtml') }} />
          </div>
        ) : (
          <div className='status__quote__content translate' lang={quotedStatus.get('language')} dangerouslySetInnerHTML={{ __html: quotedStatus.get('contentHtml') }} />
        )}

        {mediaCount > 0 && (
          <div className='status__quote__media'>
            <Icon id='picture-o' fixedWidth />
            {' '}
            <FormattedMessage id='status.quote.media' defaultMessage='{count, plural, one {# attachment} other {# attachments}}' values={{ count: mediaCount }} />
          </div>
        )}
      </div>
    );
  }

}
