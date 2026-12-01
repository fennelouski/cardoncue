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
