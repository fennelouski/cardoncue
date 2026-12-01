// One read-only source for shared brand identities: the existing CardOnCue brands table.
// No card, contact, account, location history, or unverified record is read.
export async function readCanonicalBrands(query, reviewedRows) {
  const max = 500;
  const uuid = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/;
  if (!Array.isArray(reviewedRows) || reviewedRows.length > max) throw new TypeError('invalid reviewed list');
  const ids = reviewedRows.map(row => row?.id);
  if (ids.some(id => typeof id !== 'string' || !uuid.test(id)) || new Set(ids).size !== ids.length) {
    throw new TypeError('invalid or duplicate reviewed ID');
  }
  if (!ids.length) return [];
  const result = await query(
    'SELECT id::text AS id, display_name, verified FROM brands WHERE verified IS TRUE AND id = ANY($1::uuid[]) ORDER BY id',
    [ids.slice().sort()],
  );
  if (!Array.isArray(result?.rows)) throw new TypeError('missing registry result');
  return result.rows;
}

export async function findCanonicalBrandCandidates(query, names) {
  if (!Array.isArray(names) || names.length < 1 || names.length > 40 ||
      names.some(name => typeof name !== 'string' || !name.trim() || name.length > 150 || /\p{Cc}/u.test(name))) {
    throw new TypeError('Expected 1 to 40 exact issuer names');
  }
  const exactNames = [...new Set(names.map(name => name.trim().toLowerCase()))].sort();
  const result = await query(
    `SELECT id::text AS id, display_name, website, verified IS TRUE AS verified, logo_url IS NOT NULL AS has_logo
       FROM brands
      WHERE name = ANY($1::text[]) OR lower(display_name) = ANY($1::text[])
      ORDER BY id LIMIT 41`,
    [exactNames],
  );
  if (!Array.isArray(result?.rows) || result.rows.length > 40) throw new TypeError('Too many canonical matches');
  return result.rows.map(({ id, display_name, website, verified, has_logo }) => {
    const url = typeof website === 'string' ? URL.parse(website) : null;
    const domain = url?.protocol === 'https:' || url?.protocol === 'http:' ? url.hostname : null;
    return { id, displayName: display_name, domain, verified, hasRegisteredLogo: has_logo };
  });
}
