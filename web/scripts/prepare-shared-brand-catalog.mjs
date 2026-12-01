// Read-only release preparation. Use from an authorized environment already linked to
// CardOnCue's existing production registry. Does not migrate, publish, or write rows.
// node web/scripts/prepare-shared-brand-catalog.mjs reviewed-overlay.json > candidate.json
import { readFileSync } from 'node:fs';
import { createPool } from '@vercel/postgres';
import { readCanonicalBrands } from '../lib/brand-catalog/canonical-registry.mjs';
import { makePublication, normalizeReviewedExport } from '../lib/brand-catalog/publication.mjs';

const [filename, ...rest] = process.argv.slice(2);
if (!filename || rest.length) throw new Error('Expected one shared reviewed overlay');
const { reviewedRows, ...options } = JSON.parse(readFileSync(filename, 'utf8'));
if (options.market !== 'GLOBAL' || options.profile !== 'cardoncue') throw new Error('Expected the shared CardOnCue scope');
if (!process.env.POSTGRES_URL) throw new Error('The existing CardOnCue registry connection is not configured');
const pool = createPool({ connectionString: process.env.POSTGRES_URL });
try {
  const identity = await readCanonicalBrands((text, params) => pool.query(text, params), reviewedRows);
  const candidate = { ...options, rows: normalizeReviewedExport(identity, reviewedRows) };
  makePublication(candidate);
  process.stdout.write(JSON.stringify(candidate, null, 2) + '\n');
} catch {
  // Prevent connection strings, raw records, or database internals from leaking.
  console.error('Shared catalog preparation failed; no candidate was emitted.');
  process.exitCode = 1;
} finally {
  await pool.end().catch(() => { process.exitCode = 1; });
}
