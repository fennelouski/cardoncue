// Offline only: consumes a narrowly selected verified ID/name export repackaged as JSON.
// Usage: node prepare-brand-catalog.mjs canonical-export.json reviewed-overlay.json > candidate.json
import { readFileSync } from 'node:fs';
import { makePublication, normalizeReviewedExport } from '../lib/brand-catalog/publication.mjs';

const [canonicalPath, overlayPath, ...extra] = process.argv.slice(2);
if (!canonicalPath || !overlayPath || extra.length) throw new Error('Expected canonical export and reviewed overlay JSON files');
const read = path => JSON.parse(readFileSync(path, 'utf8'));
const { reviewedRows, ...options } = read(overlayPath);
const candidate = { ...options, rows: normalizeReviewedExport(read(canonicalPath), reviewedRows) };
makePublication(candidate); // Fail before printing unsafe or invalid candidate.
process.stdout.write(JSON.stringify(candidate, null, 2) + '\n');
