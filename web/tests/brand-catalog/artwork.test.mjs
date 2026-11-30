import test from 'node:test';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { serveReviewedArtwork } from '../../lib/brand-catalog/artwork.mjs';

const label = 'synthetic.png';
const root = 'https://cardoncue.nathanfennel.com/api/catalog/v1/assets/';
const now = new Date('2026-12-01T09:00:00Z');
const request = (name = label, headers) => new Request(root + name, { headers });
// Synthetic 48×36 PNG; not in the production file registry.
const base64 = 'iVBORw0KGgoAAAANSUhEUgAAADAAAAAkCAIAAABAJy5dAAAAnklEQVR4nO3Xyw2AMAwDUCZhDsZgASZmKEDiUgkVxXZE2xApZ+ed8pmWeeuqpuaCBDUBHft6VS+gW+NlUkGlxsUkgZ4a3cSDahrRRILeNYqJAVk0tAkG2TWcCQOhGsIEgDgNarKCFA1kMoF0jd2UoAR9AnIxGRsNO4cUE9Ri8F2GmojwEPeQxUTHBrqpayYxMNxfVppcooL+9gn6M+gEoAfTG3dV8WYAAAAASUVORK5CYII=';
const bytes = Buffer.from(base64, 'base64');
const sha256 = createHash('sha256').update(bytes).digest('hex');
const files = { [label]: { base64, sha256 } };
const asset = { url: root + label, checkedOn: '2026-11-30', expiresOn: '2026-12-31' };
const manifest = asset => ({ snapshotBody: JSON.stringify({ brands: [{ asset }] }) });
const serve = (publicState = manifest(asset), req = request(), published = files) => serveReviewedArtwork(req, label, publicState, published, now);

test('serves exact same-origin bytes and a digest validator', async () => {
  const response = serve();
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('content-type'), 'image/png');
  assert.equal(response.headers.get('etag'), '"' + sha256 + '"');
  assert.deepEqual(Buffer.from(await response.arrayBuffer()), bytes);
  assert.equal(serve(manifest(asset), request(label, { 'if-none-match': '"' + sha256 + '"' })).status, 304);
});
test('unpublished, withdrawn, and expired artwork is not served', () => {
  assert.equal(serve(manifest(undefined)).status, 404);
  assert.equal(serve(manifest({ ...asset, expiresOn: '2026-12-01' })).status, 404);
  assert.equal(serve(manifest({ ...asset, url: 'https://issuer.example/synthetic.png' })).status, 404);
  assert.equal(serve(manifest(asset), request(), {}).status, 404);
});
test('does not accept URL lookups, undecodable encoding, or tampering', () => {
  assert.equal(serve(manifest(asset), request(label + '?card=never')).status, 400);
  assert.equal(serve(manifest(asset), request(), { [label]: { base64, sha256: 'bad' } }).status, 404);
  assert.equal(serve(manifest(asset), request(), { [label]: { base64: base64 + '\n', sha256 } }).status, 404);
});
