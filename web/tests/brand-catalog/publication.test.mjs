import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { mkdtemp, rm, symlink, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createHash } from 'node:crypto';
import { currentCardOnCuePublication } from '../../lib/brand-catalog/appearance-profiles.mjs';
import { catalogAssetIndex, serveAsset, verifyCatalogAssetFiles } from '../../lib/brand-catalog/assets.mjs';
import { makePublication, maxBrands, maxSnapshotBytes, normalizeReviewedExport, serveManifest, serveSnapshot } from '../../lib/brand-catalog/publication.mjs';

const input = JSON.parse(readFileSync(new URL('../../data/brand-catalog/cardoncue-nl.json', import.meta.url)));
const id = '00000000-0000-0000-0000-000000000001'; // Synthetic test identity only.
const legacy = JSON.parse(readFileSync(new URL('../../../CardOnCue/Resources/brand_registry_snapshot.json', import.meta.url)));
const issuerSeed = JSON.parse(readFileSync(new URL('../../data/brand-catalog/issuer-seed-us-2026-11-30.json', import.meta.url)));
const frozenProfiles = JSON.parse(readFileSync(new URL('../../data/brand-catalog/cardoncue-nl-appearance-profiles.json', import.meta.url)));

test('bounded fixture advertises matching bytes, conditional requests and no alternate lookups', async () => {
  const publication = makePublication(input);
  const origin = 'https://catalog.example.com';
  const url = publication.manifest.artifactPath;
  const name = url.split('/').at(-1);
  const manifest = serveManifest(new Request(origin + '/api/catalog/v1/manifest.json'), publication);
  assert.equal(manifest.status, 200);
  assert.equal(serveManifest(new Request(origin, { headers: { 'If-None-Match': 'W/' + manifest.headers.get('etag') } }), publication).status, 304);
  const res = serveSnapshot(new Request(origin + url), name, [publication]);
  assert.match(res.headers.get('cache-control'), /immutable/);
  const body = Buffer.from(await res.arrayBuffer());
  assert.equal(createHash('sha256').update(body).digest('hex'), publication.manifest.sha256);
  assert.equal(body.length, publication.manifest.size);
  assert.deepEqual(JSON.parse(body).brands, []);
  assert.equal(serveSnapshot(new Request(origin + url), 'unknown.json', [publication]).status, 404);
  assert.equal(serveSnapshot(new Request(origin + url + '?name=private'), name, [publication]).status, 400);
  assert.equal(serveSnapshot(new Request(origin + url, { headers: { 'If-None-Match': publication.manifest.etag } }), name, [publication]).status, 304);
});

test('offline exporter requires an explicitly reviewed match against canonical verified identity', () => {
  const approved = [{ id, aliases: [] }];
  const canonical = [{ id, display_name: 'Synthetic', verified: true }];
  assert.deepEqual(JSON.parse(makePublication({ ...input, rows: normalizeReviewedExport(canonical, approved) }).snapshotBody).brands.map(row => row.id), [id]);
  assert.throws(() => normalizeReviewedExport([{ ...canonical[0], primary_email: 'private' }], approved), /invalid canonical/);
  assert.throws(() => normalizeReviewedExport([{ ...canonical[0], verified: false }], approved), /missing verified/);
  assert.throws(() => normalizeReviewedExport(canonical, [{ ...approved[0], id: 'invention' }]), /missing verified/);
  assert.throws(() => makePublication({ ...input, rows: Array(maxBrands + 1).fill(approved[0]) }), /unsupported/);
});

test('current snapshot offers app appearance profiles and preserves the baseline artifact', async () => {
  const baseline = makePublication(input);
  const current = makePublication({
    ...input, reviewedOn: '2026-12-02', manifestRevision: 2, appearanceProfiles: frozenProfiles,
  });
  assert.equal(current.snapshotBody, currentCardOnCuePublication(input, legacy, issuerSeed).snapshotBody);
  assert.equal(current.manifest.sha256, '3b071d7ac694508c56297b1da5484c194d3ae6945c71fc14bab97a929ea1620e');
  const origin = 'https://catalog.example.com';
  const get = ({ manifest }) => serveSnapshot(new Request(origin + manifest.artifactPath), `${manifest.sha256}.json`, [current, baseline]);
  const { brands, appearanceProfiles } = await get(current).json();
  assert.equal(appearanceProfiles.length, 108);
  assert.deepEqual(brands, []);
  assert.equal(appearanceProfiles.find(row => row.id === 'albert-heijn').appearance.glyphRole, 'grocery-cart');
  assert.equal(appearanceProfiles.find(row => row.id === 'starbucks').appearance.glyphRole, 'coffee');
  assert.equal(appearanceProfiles.find(row => row.id === 'planetfitness').appearance.glyphRole, 'fitness');
  for (const [id, label] of [
    ['costco', 'costco wholesale'], ['safeway', 'safeway club'], ['starbucks', 'starbucks rewards'],
    ['rei', 'rei co-op'], ['amctheatres', 'amc stubs'],
  ]) {
    assert.ok(appearanceProfiles.find(row => row.id === id).aliases.some(alias => alias.label === label));
  }
  assert.ok(appearanceProfiles.every(row => Object.keys(row).length === 4));
  assert.equal(appearanceProfiles.some(row => row.id === 'louisvillepubliclibrary' || row.id === '76'), false);
  assert.equal(await get(baseline).text(), baseline.snapshotBody);
});

test('a single immutable snapshot supports at least 2,500 businesses with logos', async () => {
  const rows = Array.from({ length: 2_500 }, (_, index) => {
    const key = String(index + 1);
    const digest = createHash('sha256').update(key).digest('hex');
    return {
      id: `00000000-0000-0000-0000-${key.padStart(12, '0')}`,
      displayName: `Fixture merchant ${key}`,
      aliases: [{ label: `Fixture rewards ${key}`, market: null }],
      asset: {
        url: `https://cardoncue.nathanfennel.com/api/catalog/v1/assets/${digest}.png`,
        sourceURL: `https://example.com/fixtures/${'source-path/'.repeat(12)}${key}.png`,
        rights: 'approved', checkedOn: input.reviewedOn, expiresOn: '2027-01-01', markets: ['NL'], profiles: ['cardoncue'],
      },
    };
  });
  const publication = makePublication({ ...input, rows, appearanceProfiles: frozenProfiles });
  assert.equal(catalogAssetIndex(publication).size, 2_500);
  assert.ok(publication.manifest.size > 1024 * 1024);
  assert.ok(publication.manifest.size < maxSnapshotBytes);
  const { artifactPath, sha256 } = publication.manifest;
  const response = serveSnapshot(new Request('https://catalog.example.com' + artifactPath), sha256 + '.json', [publication]);
  assert.equal(response.status, 200);
  assert.equal((await response.json()).brands.length, 2_500);
});

test('catalog assets read only indexed, bounded image files and stop serving at expiry', async t => {
  const expiresOn = '2027-01-01';
  const bytes = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+j72UAAAAASUVORK5CYII=', 'base64');
  const name = `${createHash('sha256').update(bytes).digest('hex')}.png`;
  const url = `https://cardoncue.nathanfennel.com/api/catalog/v1/assets/${name}`;
  const asset = { url, sourceURL: 'https://example.com/media', rights: 'approved', checkedOn: input.reviewedOn, expiresOn, markets: ['NL'], profiles: ['cardoncue'] };
  const publication = makePublication({ ...input, rows: [{ id, displayName: 'Fixture logo', aliases: [], asset }] });
  const assets = catalogAssetIndex(publication);
  const directory = await mkdtemp(join(tmpdir(), 'catalog-logo-'));
  t.after(() => rm(directory, { recursive: true, force: true }));
  const expiry = Date.parse(expiresOn);
  const serve = (request, assetName = name, now = expiry - 60_000) => serveAsset(request, assetName, assets, directory, now);
  const file = join(directory, name);
  await assert.rejects(verifyCatalogAssetFiles(publication), /missing or invalid catalog logo file/);
  await assert.rejects(verifyCatalogAssetFiles(publication, directory), /missing or invalid catalog logo file/);
  assert.equal((await serve(new Request(url))).status, 404);
  await writeFile(file, Buffer.concat([bytes, Buffer.from('x')]));
  await assert.rejects(verifyCatalogAssetFiles(publication, directory), /missing or invalid catalog logo file/);
  assert.equal((await serve(new Request(url))).status, 404);
  await writeFile(file, Buffer.alloc(512 * 1024 + 1));
  assert.equal((await serve(new Request(url))).status, 404);
  await rm(file);
  const linkTarget = join(directory, 'target.png');
  await writeFile(linkTarget, bytes);
  await symlink(linkTarget, file);
  assert.equal((await serve(new Request(url))).status, 404);
  await rm(file);
  await writeFile(file, bytes);
  await verifyCatalogAssetFiles(publication, directory);
  const response = await serve(new Request(url));
  assert.match(response.headers.get('cache-control'), /max-age=60/);
  assert.equal(response.headers.get('content-type'), 'image/png');
  assert.deepEqual(Buffer.from(await response.arrayBuffer()), bytes);
  assert.equal((await serve(new Request(url, { headers: { 'If-None-Match': response.headers.get('etag') } }))).status, 304);
  assert.equal((await serve(new Request(url + '?name=private'))).status, 400);
  assert.equal((await serve(new Request(url), '../target.png')).status, 404);
  assert.equal((await serve(new Request(url), name, expiry)).status, 404);
});
