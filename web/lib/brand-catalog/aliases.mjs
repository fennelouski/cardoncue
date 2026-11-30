// Read-only matcher for reviewed, public merchant aliases. Do not send its input over the network.
export function normalizeBrandAlias(value) {
  return typeof value === 'string'
    ? value.normalize('NFKC').toLowerCase().trim().replace(/\s+/gu, ' ')
    : '';
}

/** Exact match only, preserving punctuation and accents. Market is explicit, never inferred. */
export function resolveBrandAlias(aliases, name, market) {
  const key = normalizeBrandAlias(name);
  if (!key || typeof market !== 'string' || !/^[A-Z]{2}$/.test(market)) return null;
  const matching = aliases.filter(alias => normalizeBrandAlias(alias.label) === key);
  const scoped = matching.filter(alias => alias.market === market);
  const candidates = scoped.length ? scoped : matching.filter(alias => alias.market === null);
  const ids = new Set(candidates.map(alias => alias.brandID));
  return ids.size === 1 ? [...ids][0] : null;
}
