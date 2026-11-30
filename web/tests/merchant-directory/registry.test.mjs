import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { candidateSources, discoveryRequest, openAITransport, PILOT_KEY, verifiedPilotDirectory } from '../../lib/merchant-directory/discovery.mjs';
import { readDirectory, refreshDirectory } from '../../lib/merchant-directory/registry.mjs';

const pilot = JSON.parse(readFileSync(new URL('../../data/merchant-directory/albert-heijn-nl.json', import.meta.url), 'utf8'));
const first = pilot.branches[0].sourceURL;
const sourceOutput = (...urls) => ({
  status: 'completed',
  output: [
    {type: 'message', content: [{type: 'output_text', text: 'Untrusted model text.'}]},
    {type: 'web_search_call', status: 'completed', action: {sources: urls.map(url => ({url}))}},
  ],
});
const defaultNow = Date.parse('2026-11-30T12:00:00Z');
function harness(initial = null) {
  let value = initial, token, retry = 0, budget = new Map(), calls = 0;
  let instant = defaultNow;
  const store = {
    read: async () => value,
    retryAt: async () => retry,
    acquire: async (_key, lease) => { if (token) return false; token = lease; return true; },
    reserve: async (day, cap) => { const n = budget.get(day) ?? 0; if (n >= cap) return false; budget.set(day, n + 1); return true; },
    publish: async (_key, lease, next) => { if (token !== lease) return false; value = next; retry = 0; return true; },
    backoff: async (_key, lease, until) => { if (token === lease) retry = until; },
    release: async (_key, lease) => { if (token === lease) token = undefined; },
  };
  const request = {
    store, key: PILOT_KEY, now: () => instant, dailyBudget: 1,
    discover: async () => { calls++; return candidateSources(PILOT_KEY, sourceOutput(first)); },
    verify: async () => pilot,
  };
  return { request, store, count: () => calls, setTime: t => { instant = t; }, loseLease: () => { token = undefined; } };
}

test('pilot has official IDs, no personal fields, no completeness claim, correct To Go exception', () => {
  const clean = verifiedPilotDirectory({...pilot, barcode: 'private'});
  assert.equal('barcode' in clean, false);
  assert.deepEqual(clean.branches.map(branch => branch.id), ['1246','1042','1629']);
  assert.equal(clean.coverage, 'sample');
  assert.deepEqual(clean.rules.find(rule => rule.format === 'to-go'), {
    format: 'to-go', cardAccepted: true, ordinaryBonusOffers: false, sourceURL: 'https://www.ah.nl/privacy/winkelen',
  });
  assert.throws(() => verifiedPilotDirectory({...pilot, coverage: 'complete'}));
  assert.throws(() => verifiedPilotDirectory({...pilot, branches: [pilot.branches[0], pilot.branches[0]]}));
});

test('candidates use completed tool sources only, dedupe branch IDs and strip trackers', () => {
  const sources = candidateSources(PILOT_KEY, sourceOutput(
    first + '?utm_source=foo#x', 'https://www.ah.nl/winkel/1246', 'https://evil.ah.nl/winkel/21',
    'https://ah.nl.example.com/winkel/1', 'http://www.ah.nl/winkel/1', 'https://a:b@www.ah.nl/winkel/1',
    'https://www.ah.nl:8443/winkel/1', 'https://www.ah.nl/account/me', 'https://www.ah.nl/privacy/winkelen',
  ));
  assert.deepEqual(sources, [{url: first, branchID: '1246'}, {url: 'https://www.ah.nl/privacy/winkelen', branchID: null}]);
  assert.throws(() => candidateSources(PILOT_KEY, {status: 'incomplete'}));
});

test('transport sends only fixed public query, restricts domains and does not store response', async () => {
  assert.throws(() => discoveryRequest('Albert Heijn with barcode 1234:NL', 'gpt-demo'));
  const discover = openAITransport({enabled: true, apiKey: 'stub', model: 'gpt-demo', fetcher: async (destination, init) => {
    assert.equal(destination, 'https://api.openai.com/v1/responses');
    assert.equal(init.redirect, 'error');
    const outgoing = JSON.parse(init.body);
    assert.equal(outgoing.store, false);
    assert.equal(outgoing.max_tool_calls, 2);
    assert.deepEqual(outgoing.tools[0].filters.allowed_domains, ['ah.nl']);
    assert.equal(outgoing.user_location, undefined);
    assert.match(outgoing.input, /Albert Heijn Netherlands/);
    return {ok: true, json: async () => sourceOutput(first)};
  }});
  assert.equal((await discover(PILOT_KEY))[0].branchID, '1246');
  await assert.rejects(openAITransport({apiKey: 'stub', model: 'gpt-demo', fetcher: () => assert.fail()})(PILOT_KEY), /disabled/);
});

test('shared fresh hit avoids discovery and verifier entirely', async () => {
  const h = harness({directory: pilot, refreshAfter: defaultNow + 1});
  assert.equal((await refreshDirectory(h.request)).status, 'fresh');
  assert.equal(h.count(), 0);
});

test('single refresh for simultaneous misses and subsequent fresh call', async () => {
  const h = harness();
  const [left, right] = await Promise.all([refreshDirectory(h.request), refreshDirectory(h.request)]);
  assert.deepEqual([left.status, right.status].sort(), ['busy', 'refreshed']);
  assert.equal(h.count(), 1);
  assert.equal((await refreshDirectory(h.request)).status, 'fresh');
  assert.equal((await readDirectory(h.store, PILOT_KEY, pilot)).programID, 'ah-bonuskaart');
});

test('provider outage preserves stale directory, enforces backoff and costs one attempt', async () => {
  const h = harness({directory: pilot, refreshAfter: defaultNow});
  h.request.discover = async () => { throw new Error('503'); };
  const saved = await h.store.read(PILOT_KEY);
  assert.equal((await refreshDirectory(h.request)).status, 'preserved');
  assert.deepEqual(await h.store.read(PILOT_KEY), saved);
  assert.equal((await refreshDirectory(h.request)).status, 'retry-later');
  assert.deepEqual(await readDirectory(h.store, PILOT_KEY, pilot), pilot);
});

test('a weak result cannot drop previously verified branches', async () => {
  const h = harness({directory: pilot, refreshAfter: defaultNow});
  h.request.verify = async () => ({...pilot, branches: pilot.branches.slice(0, 1)});
  assert.equal((await refreshDirectory(h.request)).status, 'preserved');
  assert.equal((await readDirectory(h.store, PILOT_KEY, pilot)).branches.length, 3);
});

test('default zero-spend and UTC daily cap block calls; fresh data remains usable', async () => {
  const h = harness();
  assert.equal((await refreshDirectory({...h.request, dailyBudget: 0})).status, 'disabled');
  assert.equal(h.count(), 0);
  const quick = {...h.request, freshnessMs: 3_600_000};
  assert.equal((await refreshDirectory(quick)).status, 'refreshed');
  h.setTime(defaultNow + 4_000_000);
  assert.equal((await refreshDirectory(quick)).status, 'budget-exhausted');
  assert.equal(h.count(), 1);
  h.setTime(defaultNow + 86_400_000);
  assert.equal((await refreshDirectory(quick)).status, 'refreshed');
  assert.equal(h.count(), 2);
});

test('late verifier cannot write after a lease expires', async () => {
  const h = harness();
  h.request.verify = async () => { h.loseLease(); return pilot; };
  assert.equal((await refreshDirectory(h.request)).status, 'lost-lease');
  assert.equal(await h.store.read(PILOT_KEY), null);
});

test('invalid cache or read failure falls back to bundled public pilot', async () => {
  const h = harness({directory: {...pilot, coverage: 'complete'}, refreshAfter: defaultNow});
  assert.deepEqual(await readDirectory(h.store, PILOT_KEY, pilot), pilot);
  assert.deepEqual(await readDirectory({read: async () => { throw new Error('offline'); }}, PILOT_KEY, pilot), pilot);
});
