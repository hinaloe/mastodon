import { connect } from 'react-redux';
import { Map as ImmutableMap } from 'immutable';
import { createSelector } from 'reselect';
import { cancelQuoteCompose } from '../../../actions/compose';
import QuoteIndicator from '../components/quote_indicator';

// New quotes are shown as they will be once accepted; edited posts show the
// actual state of their quote
const getQuote = createSelector([
  state => state.getIn(['compose', 'quoted_status_id']),
  state => state.getIn(['compose', 'id']),
  state => state.get('statuses'),
], (quotedStatusId, editedStatusId, statuses) => {
  if (!quotedStatusId) {
    return null;
  }

  const editedQuote = editedStatusId ? statuses.getIn([editedStatusId, 'quote'], null) : null;

  return editedQuote || ImmutableMap({ state: 'accepted', quoted_status: quotedStatusId });
});

const mapStateToProps = state => ({
  quote: getQuote(state),
  editing: state.getIn(['compose', 'id']) !== null,
});

const mapDispatchToProps = dispatch => ({

  onCancel () {
    dispatch(cancelQuoteCompose());
  },

});

export default connect(mapStateToProps, mapDispatchToProps)(QuoteIndicator);
