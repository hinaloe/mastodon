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
