// Read-only release preparation. Use from an authorized environment already linked to
// CardOnCue's existing production registry. Does not migrate, publish, or write rows.
// node web/scripts/prepare-shared-brand-catalog.mjs reviewed-overlay.json > candidate.json
import { readFileSync } from 'node:fs';
import { findCanonicalBrandCandidates, readCanonicalBrands } from '../lib/brand-catalog/canonical-registry.mjs';
import { makePublication, normalizeReviewedExport } from '../lib/brand-catalog/publication.mjs';
import { createCanonicalRegistryPool } from '../lib/brand-catalog/registry-pool.mjs';

const [input, ...rest] = process.argv.slice(2);
const finding = input === '--find';
if (!input || (!finding && rest.length)) throw new Error('Expected a reviewed overlay or --find followed by exact issuer names');
const pool = createCanonicalRegistryPool();
try {
  const query = (text, params) => pool.query(text, params);
  if (finding) {
    const matches = await findCanonicalBrandCandidates(query, rest);
    process.stdout.write(JSON.stringify(matches, null, 2) + '\n');
  } else {
    const { reviewedRows, ...options } = JSON.parse(readFileSync(input, 'utf8'));
    if (options.market !== 'GLOBAL' || options.profile !== 'cardoncue') throw new Error('Expected the shared CardOnCue scope');
    const identity = await readCanonicalBrands(query, reviewedRows);
    const candidate = { ...options, rows: normalizeReviewedExport(identity, reviewedRows) };
    makePublication(candidate);
    process.stdout.write(JSON.stringify(candidate, null, 2) + '\n');
  }
} catch (error) {
  // Prevent connection strings, raw records, or database internals from leaking.
  const code = typeof error?.code === 'string' && /^[A-Z0-9_]{1,30}$/.test(error.code) ? ` (${error.code})` : '';
  console.error(`Shared catalog preparation failed${code}. No candidate was emitted.`);
  process.exitCode = 1;
} finally {
  await pool.end().catch(() => { process.exitCode = 1; });
}
