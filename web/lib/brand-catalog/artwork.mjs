import { createHash } from 'node:crypto';

const origin = 'https://cardoncue.nathanfennel.com';
const namePattern = /^[A-Za-z0-9_-]{1,96}\.(?:png|webp|jpe?g)$/;
const maxBytes = 256 * 1024;
const unavailable = status => new Response(null, { status, headers: { 'Cache-Control': 'no-store' } });

function mimeFor(name, bytes) {
  if (name.endsWith('.png') && bytes.subarray(0, 8).equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]))) return 'image/png';
  if (/\.jpe?g$/.test(name) && bytes.subarray(0, 3).equals(Buffer.from([255, 216, 255]))) return 'image/jpeg';
  if (name.endsWith('.webp') && bytes.toString('ascii', 0, 4) === 'RIFF' && bytes.toString('ascii', 8, 12) === 'WEBP') return 'image/webp';
  return null;
}

export function serveReviewedArtwork(request, name, publication, approvedFiles, now = new Date()) {
  if (new URL(request.url).search) return unavailable(400);
  if (!namePattern.test(name) || !Object.hasOwn(approvedFiles, name)) return unavailable(404);
  const publicURL = origin + '/api/catalog/v1/assets/' + name;
  // Only current references authorize serving, even if old immutable snapshots remain readable.
  const active = JSON.parse(publication.snapshotBody).brands.some(({ asset }) => asset?.url === publicURL &&
    new Date(asset.checkedOn) <= now && new Date(asset.expiresOn) > now);
  if (!active) return unavailable(404);
  const file = approvedFiles[name];
  if (typeof file?.base64 !== 'string' || file.base64.length > Math.ceil(maxBytes / 3) * 4) return unavailable(404);
  const bytes = Buffer.from(file.base64, 'base64');
  const type = mimeFor(name, bytes);
  if (!type || bytes.length > maxBytes || bytes.toString('base64') !== file.base64) return unavailable(404);
  const digest = createHash('sha256').update(bytes).digest('hex');
  if (file.sha256 !== digest) return unavailable(404);
  const tag = '"' + digest + '"';
  const headers = { 'Content-Type': type, 'Content-Length': String(bytes.length), ETag: tag,
    'X-Content-Type-Options': 'nosniff', 'Cache-Control': 'public, max-age=0, must-revalidate' };
  if (request.headers.get('if-none-match')?.split(',').some(value => [tag, '*'].includes(value.trim().replace(/^W\//, '')))) {
    delete headers['Content-Length'];
    return new Response(null, { status: 304, headers });
  }
  return new Response(bytes, { headers });
}
