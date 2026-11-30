import test from 'node:test';
import assert from 'node:assert/strict';
import { normalizeBrandAlias, resolveBrandAlias } from '../../lib/brand-catalog/aliases.mjs';

test('normalizes case, width and spaces but does not invent equivalent spellings', () => {
  assert.equal(normalizeBrandAlias('  Ａlbert　Heijn  '), 'albert heijn');
  assert.notEqual(normalizeBrandAlias('A.H.'), normalizeBrandAlias('AH'));
  assert.notEqual(normalizeBrandAlias('Café'), normalizeBrandAlias('Cafe'));
});

test('matches explicit country before global fallback; never crosses into another country', () => {
  const rows = [
    { label: 'AH', market: 'NL', brandID: 'albert-heijn' },
    { label: 'AH', market: null, brandID: 'global-ah-example' }
  ];
  assert.equal(resolveBrandAlias(rows, 'ah', 'NL'), 'albert-heijn');
  assert.equal(resolveBrandAlias(rows, 'ah', 'US'), 'global-ah-example');
  assert.equal(resolveBrandAlias(rows.slice(0, 1), 'ah', 'US'), null);
  assert.equal(resolveBrandAlias(rows, 'ah', 'nl'), null);
});

test('rejects exact collisions even with an otherwise eligible global fallback', () => {
  const rows = [
    { label: 'AH', market: 'NL', brandID: 'one' },
    { label: 'ah', market: 'NL', brandID: 'two' },
    { label: 'ah', market: null, brandID: 'one' }
  ];
  assert.equal(resolveBrandAlias(rows, 'AH', 'NL'), null);
  assert.equal(resolveBrandAlias(rows.filter(row => row.brandID === 'one'), 'AH', 'NL'), 'one');
  assert.equal(resolveBrandAlias(rows, 'AH Bonuskaart', 'NL'), null);
});
