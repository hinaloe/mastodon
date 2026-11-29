import { connect } from 'react-redux';
import QuotePolicyDropdown from '../components/quote_policy_dropdown';
import { changeComposeQuotePolicy } from '../../../actions/compose';
import { openModal, closeModal } from '../../../actions/modal';
import { isUserTouching } from '../../../is_mobile';

const mapStateToProps = state => {
  const privacy = state.getIn(['compose', 'privacy']);
  const onlyAuthor = privacy === 'private' || privacy === 'direct';

  return {
    value: onlyAuthor ? 'nobody' : state.getIn(['compose', 'quote_policy']),
    disabled: onlyAuthor,
  };
};

const mapDispatchToProps = dispatch => ({

  onChange (value) {
    dispatch(changeComposeQuotePolicy(value));
  },

  isUserTouching,
  onModalOpen: props => dispatch(openModal('ACTIONS', props)),
  onModalClose: () => dispatch(closeModal()),

});

export default connect(mapStateToProps, mapDispatchToProps)(QuotePolicyDropdown);
