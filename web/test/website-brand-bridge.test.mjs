import { test } from 'node:test';
import assert from 'node:assert/strict';
import { isWebsiteBrandRequest, parseWebsiteBrandEdit } from '../lib/websiteBrandBridge.ts';

const key = 'ab'.repeat(32);
const edit = { id: '00000000-0000-4000-8000-000000000001', displayName: '  Erie Test ', website: 'https://example.org', description: '', category: 'library' };
test('only the configured 256-bit key authenticates', () => {
  assert.equal(isWebsiteBrandRequest('Bearer ' + key, key), true);
  for (const header of [null, key, 'Bearer ' + 'ab'.repeat(31), 'Bearer ' + 'cd'.repeat(32)]) {
    assert.equal(isWebsiteBrandRequest(header, key), false);
  }
  for (const secret of [undefined, '', 'bad']) assert.equal(isWebsiteBrandRequest('Bearer ' + key, secret), false);
});
test('allows only the four editable public fields plus the canonical row id', () => {
  assert.deepEqual(parseWebsiteBrandEdit(edit), { ...edit, displayName: 'Erie Test', description: null });
  for (const bad of [null, {}, { ...edit, id: 'bad' }, { ...edit, displayName: ' ' }, { ...edit, website: 'javascript:alert(1)' },
    { ...edit, website: 'https://user:pass@example.org' }, { ...edit, website: 'http://example.org' },
    { ...edit, verified: true }, { ...edit, logo_url: 'extra' }, { ...edit, description: 'x'.repeat(1501) }]) {
    assert.equal(parseWebsiteBrandEdit(bad), null);
  }
});
