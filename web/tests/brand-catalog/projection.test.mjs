import test from 'node:test';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { projectBrandCatalog } from '../../lib/brand-catalog/projection.mjs';

const rows = [
  {
    id: '00000000-0000-0000-0000-000000000001', displayName: 'Example Market', domain: 'example.com',
    aliases: [{ label: 'Market', market: 'NL' }, { label: 'Markt', market: 'DE' }],
    appearance: { glyphRole: 'shopping-bag', typographyToken: 'system-rounded', accent: { background: '#003366', foreground: '#ffffff' } }
  },
  { id: '00000000-0000-0000-0000-000000000002', displayName: 'Example Books', aliases: [] }
];
const options = { profile: 'cardoncue', market: 'NL', reviewedOn: '2026-11-30', manifestRevision: 1 };
const logo = {
  url: `https://cardoncue.nathanfennel.com/api/catalog/v1/assets/${'a'.repeat(64)}.png`,
  sourceURL: 'https://example.com/media',
  rights: 'approved', checkedOn: '2026-11-25', expiresOn: '2027-01-01', markets: ['NL'], profiles: ['cardoncue']
};

test('projection is byte stable and rollback references immutable content', () => {
  const first = projectBrandCatalog(rows, options);
  const rollback = projectBrandCatalog([...rows].reverse(), { ...options, manifestRevision: 3, rollbackOf: 1 });
  assert.deepEqual(first.bytes, rollback.bytes);
  assert.equal(first.manifest.artifactPath, rollback.manifest.artifactPath);
  assert.equal(rollback.manifest.rollbackOf, 1);
  assert.equal(first.manifest.sha256, createHash('sha256').update(first.bytes).digest('hex'));
  assert.equal(first.manifest.size, first.bytes.length);
  assert.equal(first.manifest.etag, '"' + first.manifest.sha256 + '"');
  assert.equal(JSON.parse(first.bytes).brands[0].appearance.accent.foreground, '#FFFFFF');
  assert.equal(JSON.parse(first.bytes).brands[0].aliases.some(row => row.market === 'DE'), false);
  assert.throws(() => projectBrandCatalog(rows, { ...options, rollbackOf: 1 }), /rollback/);
});

test('fails closed on private/unrecognized fields and ambiguous aliases', () => {
  assert.throws(() => projectBrandCatalog([{ ...rows[0], barcode: '1234' }], options), /unexpected field/);
  assert.throws(() => projectBrandCatalog([{ ...rows[0], aliases: [{ label: 'Market', market: 'NL', privateOCR: 'test' }] }], options), /unexpected field/);
  assert.throws(() => projectBrandCatalog([rows[0], { ...rows[1], displayName: 'market' }], options), /ambiguous/);
  assert.throws(() => projectBrandCatalog([rows[0], rows[0]], options), /duplicate/);
});

test('logo requires current rights and no credential-bearing URL', () => {
  const publish = asset => projectBrandCatalog([{ ...rows[0], asset }], options);
  assert.equal(JSON.parse(publish(logo).bytes).brands[0].asset.url, logo.url);
  assert.throws(() => publish({ ...logo, expiresOn: options.reviewedOn }), /not current/);
  assert.throws(() => publish({ ...logo, rights: 'unapproved' }), /rights/);
  assert.throws(() => publish({ ...logo, profiles: ['other-app'] }), /rights/);
  assert.throws(() => publish({ ...logo, url: logo.url + '?token=private' }), /invalid asset URL/);
  assert.throws(() => publish({ ...logo, url: 'https://cdn.example.com/logo.png' }), /invalid asset URL/);
  assert.throws(() => publish({ ...logo, url: logo.url.replace('.png', '.svg') }), /invalid asset URL/);
  assert.throws(() => publish({ ...logo, sourceURL: 'http://example.com/media' }), /invalid asset URL/);
});

test('app appearance profiles validate public fields and aliases independently of canonical rows', () => {
  const profile = { id: 'example-market', displayName: 'Example Market', aliases: [], appearance: { glyphRole: 'grocery-cart' } };
  const publish = appearanceProfiles => projectBrandCatalog(rows, { ...options, appearanceProfiles });
  assert.equal(JSON.parse(publish([profile]).bytes).appearanceProfiles[0].id, 'example-market');
  assert.throws(() => publish([{ ...profile, domain: 'example.com' }]), /unexpected field/);
  assert.throws(() => publish([{ ...profile, id: 'different-style' }, profile]), /ambiguous public alias/);
  assert.throws(() => publish([profile, profile]), /duplicate appearance profile ID/);
});

test('styling tokens do not claim brand fonts and require legible normal text', () => {
  const publish = appearance => projectBrandCatalog([{ ...rows[0], appearance }], options);
  assert.throws(() => publish({ typographyToken: 'official-font' }), /typography/);
  assert.throws(() => publish({ glyphRole: 'merchant-private-icon' }), /glyph/);
  assert.throws(() => publish({ accent: { background: '#dddddd', foreground: '#ffffff' } }), /contrast/);
  assert.throws(() => publish({ officialFontURL: 'https://example.com/font.otf' }), /unexpected field/);
});
