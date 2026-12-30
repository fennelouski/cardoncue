#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
${NODE:-node} --input-type=module - "$tmp" <<'NODE'
import { writeFileSync, readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { currentCardOnCuePublication, publicationWithIssuerArtwork } from './web/lib/brand-catalog/appearance-profiles.mjs';
import { verifyCatalogAssetFiles } from './web/lib/brand-catalog/assets.mjs';
import { projectBrandCatalog } from './web/lib/brand-catalog/projection.mjs';
import { makePublication } from './web/lib/brand-catalog/publication.mjs';

const folder = process.argv[2];
const read = path => JSON.parse(readFileSync(path, 'utf8'));
const input = read('web/data/brand-catalog/cardoncue-nl.json');
const { rows, ...options } = input;
const publication = currentCardOnCuePublication(
  input,
  read('web/data/brand-catalog/brand_registry_snapshot.json'),
  read('web/data/brand-catalog/issuer-seed-us-2026-11-30.json'),
);
const current = { manifest: publication.manifest, bytes: publication.snapshotBody };
const artwork = publicationWithIssuerArtwork(
  input,
  read('web/data/brand-catalog/cardoncue-nl-appearance-profiles.json'),
  read('web/data/brand-catalog/reviewed-issuer-artwork.json'),
);
await verifyCatalogAssetFiles(artwork, 'web/data/brand-catalog/assets');
writeFileSync(folder + '/artwork.manifest.json', artwork.manifestBody);
writeFileSync(folder + '/artwork.snapshot.json', artwork.snapshotBody);
const baseline = projectBrandCatalog(rows, options);
const reviewedOn = '2026-12-02';
const assetBytes = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+j72UAAAAASUVORK5CYII=', 'base64');
const assetHash = createHash('sha256').update(assetBytes).digest('hex');
writeFileSync(folder + '/fixture.logo.png', assetBytes);
const fixture = projectBrandCatalog([{
  id: '12345678-1234-1234-1234-123456789abc',
  displayName: 'Fixture Market',
  domain: 'example.com',
  aliases: [{ label: 'Fixture Market', market: 'NL' }],
  appearance: { accent: { background: '#0757A7', foreground: '#FFFFFF' }, glyphRole: 'shopping-bag', typographyToken: 'system-rounded' },
  asset: {
    url: `https://cardoncue.nathanfennel.com/api/catalog/v1/assets/${assetHash}.png`,
    sourceURL: 'https://example.com/media',
    rights: 'approved', checkedOn: reviewedOn, expiresOn: '2027-12-02', markets: ['NL'], profiles: ['cardoncue']
  }
}], { ...options, reviewedOn, manifestRevision: current.manifest.revision + 1 });
const largeRows = Array.from({ length: 2500 }, (_, index) => {
  const label = String(index + 1);
  const digest = createHash('sha256').update(label).digest('hex');
  return {
    id: '00000000-0000-0000-0000-' + label.padStart(12, '0'),
    displayName: 'Fixture merchant ' + label,
    aliases: [{ label: 'Fixture membership ' + label, market: null }],
    asset: {
      url: `https://cardoncue.nathanfennel.com/api/catalog/v1/assets/${digest}.png`,
      sourceURL: `https://example.com/${'fixture-path/'.repeat(12)}${label}.png`,
      rights: 'approved', checkedOn: reviewedOn, expiresOn: '2027-12-02', markets: ['NL'], profiles: ['cardoncue']
    }
  };
});
const largePublication = makePublication({ ...options, reviewedOn, rows: largeRows });
const large = { manifest: largePublication.manifest, bytes: largePublication.snapshotBody };
for (const [name,result] of Object.entries({ baseline, current, fixture, large })) {
  writeFileSync(folder + '/' + name + '.manifest.json', JSON.stringify(result.manifest));
  writeFileSync(folder + '/' + name + '.snapshot.json', result.bytes);
}
NODE
swiftc -module-cache-path "$tmp/cache" CardOnCue/CardIcon.swift scripts/CardBrandCatalogWireChecks.swift -o "$tmp/check"
"$tmp/check" "$tmp" "$PWD/web/data/brand-catalog/assets"
