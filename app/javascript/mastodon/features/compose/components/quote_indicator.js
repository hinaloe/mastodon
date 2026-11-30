import React from 'react';
import ImmutablePropTypes from 'react-immutable-proptypes';
import PropTypes from 'prop-types';
import { defineMessages, injectIntl, FormattedMessage } from 'react-intl';
import ImmutablePureComponent from 'react-immutable-pure-component';
import IconButton from 'mastodon/components/icon_button';
import Icon from 'mastodon/components/icon';
import QuotedStatus from 'mastodon/components/quoted_status';

const messages = defineMessages({
  cancel: { id: 'reply_indicator.cancel', defaultMessage: 'Cancel' },
});

// The post quoted by the post being composed. The quote of a post cannot be
// changed by editing it, so it can only be removed from new posts.
export default @injectIntl
class QuoteIndicator extends ImmutablePureComponent {

  static propTypes = {
    quote: ImmutablePropTypes.map,
    editing: PropTypes.bool,
    onCancel: PropTypes.func.isRequired,
    intl: PropTypes.object.isRequired,
  };

  handleClick = () => {
    this.props.onCancel();
  }

  render () {
    const { quote, editing, intl } = this.props;

    if (!quote) {
      return null;
    }

    return (
      <div className='quote-indicator'>
        <div className='quote-indicator__header'>
          <span className='quote-indicator__title'>
            <Icon id='quote-right' fixedWidth />
            {' '}
            <FormattedMessage id='status.quote_noun' defaultMessage='Quote' />
          </span>

          {!editing && <div className='quote-indicator__cancel'><IconButton title={intl.formatMessage(messages.cancel)} icon='times' onClick={this.handleClick} inverted /></div>}
        </div>

        <QuotedStatus quote={quote} />
      </div>
    );
  }

}
