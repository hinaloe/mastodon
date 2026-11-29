import React from 'react';
import PropTypes from 'prop-types';
import { injectIntl, defineMessages } from 'react-intl';
import PrivacyDropdown from './privacy_dropdown';

const messages = defineMessages({
  title: { id: 'compose.visibility.quote_policy', defaultMessage: 'Who can quote' },
  public: { id: 'visibility_modal.quote_public', defaultMessage: 'Anyone' },
  followers: { id: 'compose.visibility.quote_policy.followers', defaultMessage: 'Followers' },
  nobody: { id: 'visibility_modal.quote_nobody', defaultMessage: 'Just me' },
  onlyMeHint: { id: 'compose.visibility.quote_policy.only_me_hint', defaultMessage: 'When your post\'s visibility is set to Followers, it can only be quoted by you.' },
});

// Who can quote the post being composed, as in the visibility modal of
// upstream. Followers-only and direct posts can only be quoted by their
// author.
export default @injectIntl
class QuotePolicyDropdown extends React.PureComponent {

  static propTypes = {
    value: PropTypes.string.isRequired,
    onChange: PropTypes.func.isRequired,
    disabled: PropTypes.bool,
    isUserTouching: PropTypes.func,
    onModalOpen: PropTypes.func,
    onModalClose: PropTypes.func,
    intl: PropTypes.object.isRequired,
  };

  componentWillMount () {
    const { intl: { formatMessage } } = this.props;

    this.options = [
      { icon: 'globe', value: 'public', text: formatMessage(messages.public) },
      { icon: 'users', value: 'followers', text: formatMessage(messages.followers) },
      { icon: 'user', value: 'nobody', text: formatMessage(messages.nobody) },
    ];
  }

  render () {
    const { value, disabled, intl, ...other } = this.props;
    const valueOption = this.options.find(option => option.value === value) || this.options[0];
    const title = disabled ? intl.formatMessage(messages.onlyMeHint) : `${intl.formatMessage(messages.title)}: ${valueOption.text}`;

    return (
      <PrivacyDropdown
        {...other}
        value={valueOption.value}
        options={this.options}
        icon='quote-right'
        title={title}
        disabled={disabled}
      />
    );
  }

}
