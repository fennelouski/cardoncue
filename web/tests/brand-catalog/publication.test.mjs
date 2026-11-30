import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { makePublication, normalizeReviewedExport, serveManifest, serveSnapshot } from '../../lib/brand-catalog/publication.mjs';

const input = JSON.parse(readFileSync(new URL('../../data/brand-catalog/cardoncue-nl.json', import.meta.url)));
const id = '00000000-0000-0000-0000-000000000001'; // Synthetic test identity only.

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
  assert.throws(() => makePublication({ ...input, rows: Array(501).fill(approved[0]) }), /unsupported/);
});
