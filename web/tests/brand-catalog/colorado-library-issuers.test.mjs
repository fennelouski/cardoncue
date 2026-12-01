import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { makePublication, normalizeReviewedExport } from '../../lib/brand-catalog/publication.mjs';
import { normalizeBrandAlias } from '../../lib/brand-catalog/aliases.mjs';

const load = name => JSON.parse(readFileSync(new URL('../../data/brand-catalog/' + name, import.meta.url)));
const seed = load('issuer-seed-colorado-libraries-2026-11-30.json');
const usSeed = load('issuer-seed-us-2026-11-30.json');
const id = i => '00000000-0000-0000-0000-' + String(i + 1).padStart(12, '0'); // Synthetic test IDs only.
const options = { market: 'GLOBAL', profile: 'cardoncue', reviewedOn: seed.reviewedOn, manifestRevision: 1 };
const canonical = seed.issuers.map((row, i) => ({ id: id(i), display_name: row.displayName, verified: true }));
const approved = seed.issuers.map((row, i) => ({
  id: id(i), aliases: row.aliases.map(label => ({label, market: 'US'})),
  domain: new URL(row.website).hostname, appearance: row.appearance,
  publishDisplayNameAlias: row.publishDisplayNameAlias,
}));

test('Colorado issuers are distinct verified-source staging fixtures without assets or patron data', () => {
  assert.equal(seed.region, 'US-CO');
  assert.equal(seed.issuers.length, 12);
  const records = [...seed.issuers, ...usSeed.issuers];
  assert.equal(new Set(records.map(r => r.canonicalName)).size, records.length);
  for (const row of seed.issuers) {
    assert.equal(row.asset, null);
    assert.equal(row.category, 'library');
    assert.ok(row.provenance.includes(row.programURL));
    assert.equal(new URL(row.programURL).protocol, 'https:');
  }
});
test('Shared catalog keeps Colorado matches qualified without introducing ambiguous aliases', () => {
  const { manifest, snapshotBody } = makePublication({ ...options, rows: normalizeReviewedExport(canonical, approved) });
  assert.match(manifest.artifactPath, /\/cardoncue\/GLOBAL\//);
  const rows = JSON.parse(snapshotBody).brands;
  const aliases = new Map(rows.flatMap(row => row.aliases.map(a => [a.label, row])));
  const lookup = key => aliases.get(normalizeBrandAlias(key));
  assert.equal(lookup('Louisville Public Library Colorado').displayName, 'Louisville Public Library');
  assert.equal(lookup('Louisville Public Library CO').appearance.glyphRole, 'book');
  assert.equal(lookup('Louisville Public Library'), undefined);
  assert.equal(lookup('Louisville Library'), undefined);
  assert.equal(lookup('Erie Community Library').displayName, 'High Plains Library District');
  assert.equal(lookup('Clearview Library District'), undefined);
  assert.equal(rows.some(row => 'publishDisplayNameAlias' in row), false);
  const contaminated = { ...approved[0], aliases: [{label:'Louisville Public Library', market: 'US'}] };
  assert.throws(() => makePublication({ ...options, rows: normalizeReviewedExport(canonical, [contaminated]) }), /qualified aliases/);
});
