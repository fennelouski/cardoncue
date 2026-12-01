import { createHash } from 'node:crypto';
import { projectBrandCatalog } from './projection.mjs';

export const maxSnapshotBytes = 512 * 1024;
export const maxBrands = 500;

export function makePublication(input) {
  const { rows, ...options } = input;
  if (options.profile !== 'cardoncue' || !['NL', 'GLOBAL'].includes(options.market) ||
      !Array.isArray(rows) || rows.length > maxBrands) throw new TypeError('unsupported publication');
  for (const row of rows) {
    if (!Array.isArray(row.aliases) || row.aliases.length > 50) throw new TypeError('too many aliases');
  }
  const { bytes, manifest } = projectBrandCatalog(rows, options);
  if (bytes.length > maxSnapshotBytes) throw new TypeError('snapshot too large');
  return {
    manifest,
    manifestBody: JSON.stringify(manifest) + '\n',
    snapshotBody: bytes.toString('utf8'),
  };
}

export function normalizeReviewedExport(canonicalRows, approvedRows) {
  // Private DB columns must never be included in this export. Reject if present.
  if (!Array.isArray(canonicalRows) || !Array.isArray(approvedRows) || approvedRows.length > maxBrands) throw new TypeError('invalid reviewed export');
  const canonical = new Map();
  const seen = new Set();
  for (const row of canonicalRows) {
    if (!row || typeof row.id !== 'string' || typeof row.display_name !== 'string' ||
        typeof row.verified !== 'boolean' || Object.keys(row).some(k => !['id','display_name','verified'].includes(k)) ||
        seen.has(row.id)) throw new TypeError('invalid canonical export');
    seen.add(row.id);
    if (row.verified) canonical.set(row.id, row.display_name);
  }
  return approvedRows.map(approved => {
    const displayName = canonical.get(approved.id);
    if (!displayName || 'displayName' in approved) throw new TypeError('missing verified canonical identity');
    return { ...approved, displayName };
  });
}

function response(request, body, tag, caching) {
  if (new URL(request.url).search) return new Response(null, { status: 400, headers: { 'Cache-Control': 'no-store' } });
  const headers = { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': caching, ETag: tag };
  const tags = request.headers.get('if-none-match')?.split(',').map(value => value.trim().replace(/^W\//, '')) || [];
  return tags.includes(tag) || tags.includes('*') ? new Response(null, { status: 304, headers }) : new Response(body, { headers });
}

export function serveManifest(request, current) {
  // Manifest has its own validator: rollback can increment revision without changing snapshot bytes.
  const digest = createHash('sha256').update(current.manifestBody).digest('hex');
  return response(request, current.manifestBody, `"m-${digest}"`, 'public, max-age=0, must-revalidate');
}

export function serveSnapshot(request, artifact, published) {
  const entry = published.find(item => `${item.manifest.sha256}.json` === artifact);
  if (!entry) return new Response(null, { status: 404, headers: { 'Cache-Control': 'no-store' } });
  return response(request, entry.snapshotBody, entry.manifest.etag, 'public, max-age=31536000, immutable');
}
