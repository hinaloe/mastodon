import React from 'react';
import PropTypes from 'prop-types';
import ImmutablePropTypes from 'react-immutable-proptypes';
import { connect } from 'react-redux';
import { createSelector } from 'reselect';
import { OrderedSet } from 'immutable';
import { fetchAccount } from 'mastodon/actions/accounts';
import { injectIntl, defineMessages, FormattedMessage } from 'react-intl';
import Button from 'mastodon/components/button';
import Toggle from 'react-toggle';

const messages = defineMessages({
  placeholder: { id: 'report.placeholder', defaultMessage: 'Type or paste additional comments' },
});

// Besides the server of the reported account, the report can be forwarded to
// the servers of the people the reported posts reply to, as upstream does
// since Mastodon 4.2
const getRepliedToAccountIds = createSelector(
  [(state) => state.get('statuses'), (_, statusIds) => statusIds],
  (statuses, statusIds) => statusIds
    .map(statusId => statuses.getIn([statusId, 'in_reply_to_account_id']))
    .filter(accountId => !!accountId)
    .toOrderedSet(),
);

const makeMapStateToProps = () => {
  const getAvailableDomains = createSelector(
    [(state) => state.get('accounts'), (_, accountIds) => accountIds, (_, __, domain) => domain],
    (accounts, accountIds, domain) => {
      if (!domain) {
        return OrderedSet();
      }

      return OrderedSet([domain]).union(accountIds
        .map(accountId => accounts.getIn([accountId, 'acct'], '').split('@')[1])
        .filter(repliedToDomain => !!repliedToDomain));
    },
  );

  return (state, { domain, statusIds }) => {
    const repliedToAccountIds = getRepliedToAccountIds(state, statusIds);

    return {
      repliedToAccountIds,
      availableDomains: getAvailableDomains(state, repliedToAccountIds, domain),
      missingAccountIds: repliedToAccountIds.filter(accountId => !state.hasIn(['accounts', accountId])),
    };
  };
};

export default @connect(makeMapStateToProps)
@injectIntl
class Comment extends React.PureComponent {

  static propTypes = {
    onSubmit: PropTypes.func.isRequired,
    comment: PropTypes.string.isRequired,
    onChangeComment: PropTypes.func.isRequired,
    intl: PropTypes.object.isRequired,
    isSubmitting: PropTypes.bool,
    isRemote: PropTypes.bool,
    domain: PropTypes.string,
    statusIds: ImmutablePropTypes.orderedSet.isRequired,
    availableDomains: ImmutablePropTypes.orderedSet.isRequired,
    missingAccountIds: ImmutablePropTypes.orderedSet.isRequired,
    selectedDomains: ImmutablePropTypes.orderedSet.isRequired,
    onToggleDomain: PropTypes.func.isRequired,
    dispatch: PropTypes.func.isRequired,
  };

  componentDidMount () {
    const { availableDomains, missingAccountIds, onToggleDomain, dispatch } = this.props;

    // Pre-select the known domains, and load the replied-to accounts we do
    // not have yet, whose domains are pre-selected once they arrive
    availableDomains.forEach(domain => onToggleDomain(domain, true));
    missingAccountIds.forEach(accountId => dispatch(fetchAccount(accountId)));
  }

  componentDidUpdate (prevProps) {
    const { availableDomains, onToggleDomain } = this.props;

    availableDomains.subtract(prevProps.availableDomains).forEach(domain => onToggleDomain(domain, true));
  }

  handleClick = () => {
    const { onSubmit } = this.props;
    onSubmit();
  };

  handleChange = e => {
    const { onChangeComment } = this.props;
    onChangeComment(e.target.value);
  };

  handleKeyDown = e => {
    if (e.keyCode === 13 && (e.ctrlKey || e.metaKey)) {
      this.handleClick();
    }
  };

  handleToggleDomain = e => {
    const { onToggleDomain } = this.props;
    onToggleDomain(e.target.value, e.target.checked);
  };

  render () {
    const { comment, isRemote, availableDomains, selectedDomains, isSubmitting, intl } = this.props;

    return (
      <React.Fragment>
        <h3 className='report-dialog-modal__title'><FormattedMessage id='report.comment.title' defaultMessage='Is there anything else you think we should know?' /></h3>

        <textarea
          className='report-dialog-modal__textarea'
          placeholder={intl.formatMessage(messages.placeholder)}
          value={comment}
          onChange={this.handleChange}
          onKeyDown={this.handleKeyDown}
          disabled={isSubmitting}
        />

        {isRemote && (
          <React.Fragment>
            <p className='report-dialog-modal__lead'><FormattedMessage id='report.forward_hint' defaultMessage='The account is from another server. Send an anonymized copy of the report there as well?' /></p>

            {availableDomains.map(domain => (
              <label className='report-dialog-modal__toggle' key={`toggle-${domain}`}>
                <Toggle checked={selectedDomains.includes(domain)} disabled={isSubmitting} onChange={this.handleToggleDomain} value={domain} />
                <FormattedMessage id='report.forward' defaultMessage='Forward to {target}' values={{ target: domain }} />
              </label>
            ))}
          </React.Fragment>
        )}

        <div className='flex-spacer' />

        <div className='report-dialog-modal__actions'>
          <Button onClick={this.handleClick} disabled={isSubmitting}><FormattedMessage id='report.submit' defaultMessage='Submit report' /></Button>
        </div>
      </React.Fragment>
    );
  }

}
