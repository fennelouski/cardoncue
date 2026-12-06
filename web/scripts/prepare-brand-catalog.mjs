// Offline only: consumes a narrowly selected verified ID/name export repackaged as JSON.
// Usage: node prepare-brand-catalog.mjs canonical-export.json reviewed-overlay.json [asset-directory] > candidate.json
import { readFileSync } from 'node:fs';
import { verifyCatalogAssetFiles } from '../lib/brand-catalog/assets.mjs';
import { makePublication, normalizeReviewedExport } from '../lib/brand-catalog/publication.mjs';

const [canonicalPath, overlayPath, assetDirectory, ...extra] = process.argv.slice(2);
if (!canonicalPath || !overlayPath || extra.length) throw new Error('Expected canonical export, reviewed overlay and optional logo directory');
const read = path => JSON.parse(readFileSync(path, 'utf8'));
const { reviewedRows, ...options } = read(overlayPath);
const candidate = { ...options, rows: normalizeReviewedExport(read(canonicalPath), reviewedRows) };
const publication = makePublication(candidate);
await verifyCatalogAssetFiles(publication, assetDirectory);
process.stdout.write(JSON.stringify(candidate, null, 2) + '\n');
