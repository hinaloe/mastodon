import React from 'react';
import { connect } from 'react-redux';
import ImmutablePureComponent from 'react-immutable-pure-component';
import PropTypes from 'prop-types';
import ImmutablePropTypes from 'react-immutable-proptypes';
import { debounce } from 'lodash';
import { defineMessages, injectIntl, FormattedMessage } from 'react-intl';
import LoadingIndicator from '../../components/loading_indicator';
import { fetchQuotes, expandQuotes } from '../../actions/quotes';
import Column from '../ui/components/column';
import ColumnHeader from '../../components/column_header';
import StatusList from '../../components/status_list';
import Icon from 'mastodon/components/icon';
import { me } from '../../initial_state';

const messages = defineMessages({
  title: { id: 'status.quotes_title', defaultMessage: 'Post Quotes' },
  refresh: { id: 'refresh', defaultMessage: 'Refresh' },
});

const mapStateToProps = (state, { params: { statusId } }) => {
  const quotedAccountId = state.getIn(['statuses', statusId, 'account']);

  return {
    isCorrectStatusId: state.getIn(['status_lists', 'quotes', 'statusId']) === statusId,
    statusIds: state.getIn(['status_lists', 'quotes', 'items']),
    isLoading: state.getIn(['status_lists', 'quotes', 'isLoading'], true),
    hasMore: !!state.getIn(['status_lists', 'quotes', 'next']),
    quotedAccountId,
    quotedAccount: quotedAccountId ? state.getIn(['accounts', quotedAccountId]) : null,
    domain: state.getIn(['meta', 'domain']),
  };
};

// The posts quoting a post, as upstream lists them. Their author can remove
// their post from any of them through its menu.
export default @connect(mapStateToProps)
@injectIntl
class Quotes extends ImmutablePureComponent {

  static propTypes = {
    params: PropTypes.object.isRequired,
    dispatch: PropTypes.func.isRequired,
    statusIds: ImmutablePropTypes.list,
    isCorrectStatusId: PropTypes.bool,
    isLoading: PropTypes.bool,
    hasMore: PropTypes.bool,
    quotedAccountId: PropTypes.string,
    quotedAccount: ImmutablePropTypes.map,
    domain: PropTypes.string,
    multiColumn: PropTypes.bool,
    intl: PropTypes.object.isRequired,
  };

  componentWillMount () {
    this.props.dispatch(fetchQuotes(this.props.params.statusId));
  }

  componentWillReceiveProps (nextProps) {
    if (nextProps.params.statusId !== this.props.params.statusId && nextProps.params.statusId) {
      this.props.dispatch(fetchQuotes(nextProps.params.statusId));
    }
  }

  handleRefresh = () => {
    this.props.dispatch(fetchQuotes(this.props.params.statusId));
  }

  handleLoadMore = debounce(() => {
    this.props.dispatch(expandQuotes(this.props.params.statusId));
  }, 300, { leading: true })

  renderDisclaimer () {
    const { quotedAccountId, quotedAccount, domain } = this.props;

    if (quotedAccountId === me) {
      return null;
    } else if (quotedAccount && quotedAccount.get('username') === quotedAccount.get('acct')) {
      // Local account, we know this to be exhaustive
      return (
        <div className='follow_requests-unlocked_explanation'>
          <FormattedMessage id='status.quotes.local_other_disclaimer' defaultMessage='Quotes rejected by the author will not be shown.' />
        </div>
      );
    }

    return (
      <div className='follow_requests-unlocked_explanation'>
        <FormattedMessage
          id='status.quotes.remote_other_disclaimer'
          defaultMessage='Only quotes from {domain} are guaranteed to be shown here. Quotes rejected by the author will not be shown.'
          values={{ domain: <strong>{domain}</strong> }}
        />
      </div>
    );
  }

  render () {
    const { intl, statusIds, isCorrectStatusId, isLoading, hasMore, multiColumn } = this.props;

    if (!statusIds || !isCorrectStatusId) {
      return (
        <Column>
          <LoadingIndicator />
        </Column>
      );
    }

    const emptyMessage = <FormattedMessage id='status.quotes.empty' defaultMessage='No one has quoted this post yet. When someone does, it will show up here.' />;

    return (
      <Column bindToDocument={!multiColumn} label={intl.formatMessage(messages.title)}>
        <ColumnHeader
          icon='quote-right'
          title={intl.formatMessage(messages.title)}
          showBackButton
          multiColumn={multiColumn}
          extraButton={(
            <button className='column-header__button' title={intl.formatMessage(messages.refresh)} aria-label={intl.formatMessage(messages.refresh)} onClick={this.handleRefresh}><Icon id='refresh' /></button>
          )}
        />

        <StatusList
          scrollKey='quotes_timeline'
          statusIds={statusIds}
          hasMore={hasMore}
          isLoading={isLoading}
          onLoadMore={this.handleLoadMore}
          emptyMessage={emptyMessage}
          prepend={this.renderDisclaimer()}
          alwaysPrepend
          bindToDocument={!multiColumn}
        />
      </Column>
    );
  }

}
