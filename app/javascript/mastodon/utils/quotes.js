// States in which the quoted post can be shown, possibly behind a notice
// that lets the reader show it anyway
export const DISPLAYABLE_QUOTE_STATES = ['accepted', 'blocked_account', 'blocked_domain', 'muted_account'];

// Whether the post quoted by a status is shown, in which case the "RE: <link>"
// fallback paragraph of the status is redundant. Otherwise, as for pending,
// revoked or unavailable quotes, the fallback link is the only way to reach
// the quoted post.
//
// `quote` is the normalized quote of a status: `{ state, quoted_status }`
export const isQuotedStatusDisplayed = quote => !!(quote && quote.quoted_status && DISPLAYABLE_QUOTE_STATES.includes(quote.state));

// The state in which to show a quoted post, taking into account what the
// server may not have known when rendering it, as public and hashtag streams
// are rendered for everyone: the relationship of the viewer with its author,
// and the viewer's keyword filters, which the server does not apply to
// quoted posts.
//
// Returns the state given by the server, or one of `unauthorized`,
// `blocked_domain`, `blocked_account`, `muted_account`, `filtered` (shown on
// demand) and `filtered_hidden` (never shown, for irreversible filters).
export const getQuoteDisplayState = (state, { quotedStatus, account, relationship, filtersRegex, me }) => {
  if (state !== 'accepted' || !quotedStatus || !account || account.get('id') === me) {
    return state;
  }

  // Same order as the server
  if (relationship) {
    if (relationship.get('blocked_by')) {
      return 'unauthorized';
    } else if (relationship.get('domain_blocking')) {
      return 'blocked_domain';
    } else if (relationship.get('blocking')) {
      return 'blocked_account';
    } else if (relationship.get('muting')) {
      return 'muted_account';
    }
  }

  const [dropRegex, regex] = Array.isArray(filtersRegex) ? filtersRegex : [];
  const searchIndex = quotedStatus.get('search_index') || '';

  if (dropRegex && dropRegex.test(searchIndex)) {
    return 'filtered_hidden';
  } else if (regex && regex.test(searchIndex)) {
    return 'filtered';
  }

  return state;
};

const QUOTABLE_VISIBILITIES = ['public', 'unlisted'];

// Whether the viewer can quote a status, from its `quote_approval`, as
// upstream does. Returns `automatic` or `manual` when the server said so,
// `private` for posts which cannot be quoted because of their visibility,
// `followers` when only followers of the author can, and `denied`.
//
// Unlike upstream, which hydrates every payload for its viewer, posts
// received through public and hashtag streams are rendered without one, so
// they always say `denied`. When the policy could let the viewer quote such
// a post, `unknown` is returned instead: the post is then fetched again
// before quoting it.
//
// `status` is a status with its account, and `relationship` the
// relationship of the viewer with its author, if known.
export const getQuotePermission = (status, { me, relationship } = {}) => {
  if (!me || !status) {
    return 'denied';
  }

  const visibility = status.get('visibility');
  const isMine = status.getIn(['account', 'id']) === me;

  if (!(QUOTABLE_VISIBILITIES.includes(visibility) || (isMine && visibility === 'private'))) {
    return 'private';
  }

  const currentUser = status.getIn(['quote_approval', 'current_user']);

  if (currentUser === 'automatic' || currentUser === 'manual') {
    return currentUser;
  }

  const policies = [status.getIn(['quote_approval', 'automatic']), status.getIn(['quote_approval', 'manual'])];
  const allows = key => policies.some(policy => policy && policy.includes(key));

  if (allows('public')) {
    return currentUser === 'denied' ? 'unknown' : 'denied';
  } else if (allows('followers')) {
    // Without the relationship, the post is fetched again when quoted
    if (!relationship) {
      return 'unknown';
    }

    return relationship.get('following') ? 'unknown' : 'followers';
  }

  return 'denied';
};

export const isQuoteAllowed = permission => ['automatic', 'manual', 'unknown'].includes(permission);
