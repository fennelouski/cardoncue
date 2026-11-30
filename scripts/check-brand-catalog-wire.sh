#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
${NODE:-node} --input-type=module - "$tmp" <<'NODE'
import { writeFileSync, readFileSync } from 'node:fs';
import { projectBrandCatalog } from './web/lib/brand-catalog/projection.mjs';

const folder = process.argv[2];
const { rows, ...options } = JSON.parse(readFileSync('web/data/brand-catalog/cardoncue-nl.json','utf8'));
const baseline = projectBrandCatalog(rows, options);
const fixture = projectBrandCatalog([{
  id: '12345678-1234-1234-1234-123456789abc',
  displayName: 'Fixture Market',
  aliases: [{ label: 'Fixture Market', market: 'NL' }],
  appearance: { accent: { background: '#0757A7', foreground: '#FFFFFF' }, glyphRole: 'shopping-bag', typographyToken: 'system-rounded' }
}], { ...options, manifestRevision: options.manifestRevision + 1 });
for (const [name,result] of Object.entries({ baseline, fixture })) {
  writeFileSync(folder + '/' + name + '.manifest.json', JSON.stringify(result.manifest));
  writeFileSync(folder + '/' + name + '.snapshot.json', result.bytes);
}
NODE
swiftc -module-cache-path "$tmp/cache" CardOnCue/CardIcon.swift scripts/CardBrandCatalogWireChecks.swift -o "$tmp/check"
"$tmp/check" "$tmp"
