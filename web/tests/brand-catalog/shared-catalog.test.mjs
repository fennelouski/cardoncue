import test from 'node:test';
import assert from 'node:assert/strict';
import { normalizeReviewedExport, makePublication, serveSnapshot } from '../../lib/brand-catalog/publication.mjs';

const config = { market: 'GLOBAL', profile: 'cardoncue', reviewedOn: '2026-12-01', manifestRevision: 1 };
const id = last => '12345678-1234-1234-1234-123456789ab' + last;
const verified = (n, name) => ({ id: id(n), display_name: name, verified: true });
const alias = (label, market) => ({ label, market });
const a = verified('1', 'Example (NL)');
const b = verified('2', 'Example (US)');
const legacyName = 'Example Issuer';
const logo = { url: 'https://cardoncue.nathanfennel.com/api/catalog/v1/assets/example-1.png', sourceURL: 'https://example.com/media', rights: 'approved', markets: ['GLOBAL'], profiles: ['cardoncue'], checkedOn: '2026-11-30', expiresOn: '2026-12-31' };
const overlays = [
  { id: a.id, aliases: [alias(legacyName, 'NL'), alias('Example Netherlands', 'NL')] },
  { id: b.id, aliases: [alias(legacyName, 'US'), alias('Example Colorado', 'US')], asset: logo }
];
test('one canonical export produces one shared payload, preserves exact issuer IDs and omits ambiguous labels', async () => {
  const publication = makePublication({ ...config, rows: normalizeReviewedExport([a, b], overlays) });
  const payload = JSON.parse(publication.snapshotBody);
  assert.equal(payload.market, 'GLOBAL');
  assert.deepEqual(payload.brands.map(v => v.id), [a.id, b.id]);
  assert.deepEqual(payload.brands.map(v => v.aliases.some(x => x.label === 'example issuer')), [false, false]);
  assert.ok(payload.brands[0].aliases.some(x => x.label === 'example netherlands'));
  assert.ok(payload.brands[1].aliases.some(x => x.label === 'example colorado'));
  assert.equal(payload.brands[1].asset.url, logo.url);
  const url = 'https://cardoncue.nathanfennel.com' + publication.manifest.artifactPath;
  assert.match(url, /\/GLOBAL\//);
  const response = serveSnapshot(new Request(url), publication.manifest.sha256 + '.json', [publication]);
  assert.equal(response.status, 200);
  assert.equal(await response.text(), publication.snapshotBody);
});
test('no second registry, unverified IDs, regional-only artwork or private columns admitted', () => {
  assert.throws(() => normalizeReviewedExport([a], overlays), /missing verified/);
  assert.throws(() => normalizeReviewedExport([a, { ...b, private: true }], overlays), /invalid canonical/);
  assert.throws(() => normalizeReviewedExport([a, { ...b, verified: false }], overlays), /missing verified/);
  const bRegionOnly = { ...overlays[1], asset: { ...logo, markets: ['US'] } };
  assert.throws(() => makePublication({ ...config, rows: normalizeReviewedExport([b], [bRegionOnly]) }), /rights not confirmed/);
});

test('canonical source performs one bounded read through the existing registry connection', async () => {
  const { readCanonicalBrands } = await import('../../lib/brand-catalog/canonical-registry.mjs');
  const calls = [];
  const query = async (...args) => { calls.push(args); return { rows: [a, b] }; };
  assert.deepEqual(await readCanonicalBrands(query, overlays.slice().reverse()), [a, b]);
  assert.equal(calls.length, 1);
  assert.match(calls[0][0], /^SELECT id::text AS id, display_name, verified FROM brands WHERE verified IS TRUE AND id = ANY/);
  assert.deepEqual(calls[0][1], [[a.id, b.id]]);
  assert.deepEqual(await readCanonicalBrands(query, []), []);
  await assert.rejects(readCanonicalBrands(query, [overlays[0], overlays[0]]), /duplicate/);
  assert.equal(calls.length, 1);
});

test('issuer lookup uses exact identities and exposes no stored logo URL or contact data', async () => {
  const { findCanonicalBrandCandidates } = await import('../../lib/brand-catalog/canonical-registry.mjs');
  const calls = [];
  const query = async (...args) => {
    calls.push(args);
    return { rows: [{ id: a.id, display_name: a.display_name, website: 'https://example.org/private?secret=never',
      verified: false, has_logo: true }] };
  };
  assert.deepEqual(await findCanonicalBrandCandidates(query, ['  Example (NL) ', 'example (nl)']), [
    { id: a.id, displayName: a.display_name, domain: 'example.org', verified: false, hasRegisteredLogo: true },
  ]);
  assert.deepEqual(calls[0][1], [['example (nl)']]);
  assert.match(calls[0][0], /name = ANY\(\$1::text\[\]\).*LIMIT 41/s);
  await assert.rejects(findCanonicalBrandCandidates(query, []), /1 to 40/);
  assert.equal(calls.length, 1);
});
