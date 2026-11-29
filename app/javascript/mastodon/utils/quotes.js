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
