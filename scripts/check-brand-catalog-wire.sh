#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
${NODE:-node} --input-type=module - "$tmp" <<'NODE'
import { writeFileSync, readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
const src = resolve(process.env.CATALOG_SERVER_ROOT || '.');
const { projectBrandCatalog } = await import(pathToFileURL(resolve(src,'web/lib/brand-catalog/projection.mjs')));

const folder = process.argv[2];
const { rows, ...options } = JSON.parse(readFileSync(resolve(src,'web/data/brand-catalog/cardoncue-global.json'),'utf8'));
const baseline = projectBrandCatalog(rows, options);
const fixture = projectBrandCatalog([{
  id: '12345678-1234-1234-1234-123456789abc',
  displayName: 'Fixture Market',
  aliases: [{ label: 'Fixture Market', market: 'NL' }, { label: 'Shared Label', market: 'NL' }],
  appearance: { accent: { background: '#0757A7', foreground: '#FFFFFF' }, glyphRole: 'shopping-bag', typographyToken: 'system-rounded' }
}, {
  id: '12345678-1234-1234-1234-123456789abd',
  displayName: 'Colorado Fixture Market',
  aliases: [{ label: 'Colorado Fixture Market', market: 'US' }, { label: 'Shared Label', market: 'US' }],
  asset: { url: 'https://cardoncue.nathanfennel.com/api/catalog/v1/assets/example-1.png', sourceURL: 'https://example.com/media',
    rights: 'approved', markets: ['GLOBAL'], profiles: ['cardoncue'], checkedOn: '2026-11-30', expiresOn: '2026-12-31' }
}], { ...options, manifestRevision: options.manifestRevision + 1 });
const old = projectBrandCatalog([], { ...options, market: 'NL' });
for (const [name,result] of Object.entries({ baseline, fixture, old })) {
  writeFileSync(folder + '/' + name + '.manifest.json', JSON.stringify(result.manifest));
  writeFileSync(folder + '/' + name + '.snapshot.json', result.bytes);
}
NODE
swiftc -module-cache-path "$tmp/cache" CardOnCue/CardIcon.swift scripts/CardBrandCatalogWireChecks.swift -o "$tmp/check"
"$tmp/check" "$tmp"
