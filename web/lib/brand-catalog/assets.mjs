import { createHash } from 'node:crypto';
import { constants } from 'node:fs';
import { open } from 'node:fs/promises';
import { join } from 'node:path';

export const artworkOrigin = 'https://stockmedia.nathanfennel.com/media/cardoncue-catalog';
const assetDirectories = [
  'https://cardoncue.nathanfennel.com/api/catalog/v1/assets/',
  `${artworkOrigin}/api/catalog/v1/assets/`,
];
const assetPattern = /^([0-9a-f]{64})\.(png|webp|jpg)$/;
const maxAssetBytes = 512 * 1024;
const types = {
  png: 'image/png',
  webp: 'image/webp',
  jpg: 'image/jpeg',
};

export function catalogAssetName(url) {
  const directory = assetDirectories.find(prefix => url.startsWith(prefix));
  if (!directory) return null;
  const name = url.slice(directory.length);
  return assetPattern.test(name) ? name : null;
}

function hasImageSignature(bytes, format) {
  switch (format) {
    case 'png': return bytes.subarray(0, 8).equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]));
    case 'webp': return bytes.toString('ascii', 0, 4) === 'RIFF' && bytes.toString('ascii', 8, 12) === 'WEBP';
    case 'jpg': return bytes.subarray(0, 3).equals(Buffer.from([255, 216, 255]));
    default: return false;
  }
}

export function catalogAssetIndex(publication) {
  const assets = new Map();
  const { brands, appearanceProfiles = [] } = JSON.parse(publication.snapshotBody);
  for (const { asset } of [...brands, ...appearanceProfiles]) {
    if (!asset) continue;
    const name = catalogAssetName(asset.url);
    const expiresAt = Date.parse(asset.expiresOn);
    if (!name || !Number.isFinite(expiresAt)) throw new TypeError('invalid published catalog asset');
    const [, digest, format] = assetPattern.exec(name);
    if ((assets.get(name)?.expiresAt ?? 0) < expiresAt) {
      assets.set(name, { digest, format, contentType: types[format], expiresAt });
    }
  }
  return assets;
}

async function readAsset(directory, name, asset) {
  // Only content-addressed files are eligible. Do not walk user-supplied paths or symlinks.
  if (!assetPattern.test(name)) return null;
  let file;
  try {
    file = await open(join(directory, name), constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
    const stats = await file.stat();
    if (!stats.isFile() || stats.size < 1 || stats.size > maxAssetBytes) return null;
    const bytes = Buffer.alloc(stats.size);
    const { bytesRead } = await file.read(bytes, 0, bytes.length, 0);
    if (bytesRead !== bytes.length || !hasImageSignature(bytes, asset.format) ||
        createHash('sha256').update(bytes).digest('hex') !== asset.digest) return null;
    return bytes;
  } catch (error) {
    if (error?.code === 'ENOENT' || error?.code === 'ELOOP') return null;
    throw error;
  } finally {
    await file?.close();
  }
}

export async function verifyCatalogAssetFiles(publication, directory) {
  for (const [name, asset] of catalogAssetIndex(publication)) {
    if (!directory || !await readAsset(directory, name, asset)) {
      throw new TypeError(`missing or invalid catalog logo file: ${name}`);
    }
  }
}

export async function serveAsset(request, name, assets, directory, now = Date.now()) {
  const unavailable = { 'Cache-Control': 'no-store' };
  if (new URL(request.url).search) return new Response(null, { status: 400, headers: unavailable });
  const asset = assets.get(name);
  if (!asset || asset.expiresAt <= now) return new Response(null, { status: 404, headers: unavailable });
  const bytes = await readAsset(directory, name, asset);
  if (!bytes) return new Response(null, { status: 404, headers: unavailable });
  const cacheSeconds = Math.min(3600, Math.floor((asset.expiresAt - now) / 1000));
  const tag = `"${asset.digest}"`;
  const headers = {
    'Cache-Control': `public, max-age=${cacheSeconds}, immutable`,
    'Content-Type': asset.contentType,
    'X-Content-Type-Options': 'nosniff',
    ETag: tag,
  };
  const tags = request.headers.get('if-none-match')?.split(',').map(value => value.trim().replace(/^W\//, '')) || [];
  if (tags.includes(tag) || tags.includes('*')) return new Response(null, { status: 304, headers });
  return new Response(new Uint8Array(bytes), { headers: { ...headers, 'Content-Length': String(bytes.length) } });
}
