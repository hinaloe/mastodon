import {
  SET_BROWSER_SUPPORT,
  SET_SUBSCRIPTION,
  CLEAR_SUBSCRIPTION,
  SET_ALERTS,
  setAlerts,
} from './setter';
import { register, saveSettings } from './registerer';

export {
  SET_BROWSER_SUPPORT,
  SET_SUBSCRIPTION,
  CLEAR_SUBSCRIPTION,
  SET_ALERTS,
  register,
};

export function changeAlerts(path, value) {
  return dispatch => {
    dispatch(setAlerts(path, value));

    // Edits of quoted posts are pushed along with edits, as upstream
    // notifies of them with the settings of edits
    if (path.length === 2 && path[0] === 'alerts' && path[1] === 'update') {
      dispatch(setAlerts(['alerts', 'quoted_update'], value));
    }

    dispatch(saveSettings());
  };
}
