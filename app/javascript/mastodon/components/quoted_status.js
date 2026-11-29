import React from 'react';
import PropTypes from 'prop-types';
import ImmutablePropTypes from 'react-immutable-proptypes';
import ImmutablePureComponent from 'react-immutable-pure-component';
import { connect } from 'react-redux';
import { FormattedMessage } from 'react-intl';
import api from 'mastodon/api';
import { importFetchedStatus } from 'mastodon/actions/importer';
import Avatar from './avatar';
import DisplayName from './display_name';
import Icon from './icon';

// States in which the quoted post can be shown
const DISPLAYABLE_STATES = ['accepted', 'blocked_account', 'blocked_domain', 'muted_account'];

const mapStateToProps = (state, { quote }) => {
  const quotedStatus = state.getIn(['statuses', quote.get('quoted_status')], null);

  return {
    quotedStatus,
    account: quotedStatus ? state.getIn(['accounts', quotedStatus.get('account')], null) : null,
  };
};

// Posts quoted by quoted posts are not embedded in API responses, so they
// may have to be fetched when such a quoted post is opened
const mapDispatchToProps = dispatch => ({
  onFetch (id) {
    dispatch((_, getState) => api(getState).get(`/api/v1/statuses/${id}`).then(response => {
      dispatch(importFetchedStatus(response.data));
    }).catch(() => {}));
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
    quotedStatus: ImmutablePropTypes.map,
    account: ImmutablePropTypes.map,
    onFetch: PropTypes.func.isRequired,
  };

  state = {
    revealed: false,
  };

  componentDidMount () {
    this._fetchIfMissing();
  }

  componentDidUpdate (prevProps) {
    if (prevProps.quote.get('quoted_status') !== this.props.quote.get('quoted_status')) {
      this._fetchIfMissing();
    }
  }

  _fetchIfMissing () {
    const { quote, quotedStatus, onFetch } = this.props;
    const id = quote.get('quoted_status');

    if (id && !quotedStatus && DISPLAYABLE_STATES.includes(quote.get('state'))) {
      onFetch(id);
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

  render () {
    const { quote, quotedStatus, account } = this.props;
    const state = quote.get('state');

    if (state === 'pending') {
      return this.renderPlaceholder(<FormattedMessage id='status.quote_error.pending_approval' defaultMessage='Quote pending approval' />);
    } else if (state === 'revoked') {
      return this.renderPlaceholder(<FormattedMessage id='status.quote_error.revoked' defaultMessage='Quote removed by the author of the quoted post' />);
    } else if (!quotedStatus || !account || !DISPLAYABLE_STATES.includes(state)) {
      return this.renderPlaceholder(<FormattedMessage id='status.quote_error.not_available' defaultMessage='Quoted post unavailable' />);
    }

    if (state !== 'accepted' && !this.state.revealed) {
      const action = (
        <button className='status__quote__reveal' onClick={this.handleReveal}>
          <FormattedMessage id='status.quote_error.reveal' defaultMessage='Show anyway' />
        </button>
      );

      switch (state) {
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
