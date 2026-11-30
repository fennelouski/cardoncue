import { randomUUID } from 'node:crypto';
import { PILOT_KEY, verifiedPilotDirectory } from './discovery.mjs';

const DAY = 86400_000;
const HOUR = 3600_000;
const LEASE_SECONDS = 60;
function check(key) {
  if (key !== PILOT_KEY) throw new Error('Merchant and market are not registered');
}
function safePrevious(value) {
  try {
    return value && Number.isSafeInteger(value.refreshAfter)
      ? { directory: verifiedPilotDirectory(value.directory), refreshAfter: value.refreshAfter }
      : null;
  } catch { return null; }
}

// Public reads never refresh or spend. The fallback is vetted bundled data.
export async function readDirectory(store, key, fallback) {
  check(key);
  try {
    const previous = safePrevious(await store?.read(key));
    if (previous) return previous.directory;
  } catch { /* keep the bundled fallback operational */ }
  return verifiedPilotDirectory(fallback);
}

// Run from one authorized worker, not from incoming app traffic. Store must
// coordinate leases and budget across instances. Verify is an independent
// source-admission function; search suggestions are not admission.
export async function refreshDirectory({store, key, discover, verify, now = Date.now, freshnessMs = 30 * DAY, dailyBudget = 0}) {
  check(key);
  if (!Number.isInteger(dailyBudget) || dailyBudget < 0 || dailyBudget > 20 ||
      !Number.isSafeInteger(freshnessMs) || freshnessMs < HOUR || freshnessMs > 365 * DAY) throw new Error('Invalid directory limits');
  const result = async () => {
    const value = safePrevious(await store.read(key));
    return { value, fresh: value && value.refreshAfter > now(), retryAt: await store.retryAt(key) };
  };
  const outcome = (status, value) => ({status, directory: value?.directory ?? null});
  let state = await result();
  if (state.fresh) return outcome('fresh', state.value);
  if (state.retryAt > now()) return outcome('retry-later', state.value);
  if (dailyBudget === 0) return outcome('disabled', state.value);
  const token = randomUUID();
  if (!await store.acquire(key, token, LEASE_SECONDS)) return outcome('busy', state.value);
  try {
    state = await result();
    if (state.fresh) return outcome('fresh', state.value);
    if (state.retryAt > now()) return outcome('retry-later', state.value);
    const day = new Date(now()).toISOString().slice(0, 10);
    if (!await store.reserve(day, dailyBudget)) return outcome('budget-exhausted', state.value);
    try {
      const candidates = await discover(key);
      if (!Array.isArray(candidates) || candidates.length === 0) throw new Error('No candidate sources');
      const directory = verifiedPilotDirectory(await verify(candidates, state.value?.directory ?? null));
      // A bounded refresh cannot infer closures from missing search results.
      if (state.value?.directory.branches.some(previous => !directory.branches.some(branch => branch.id === previous.id))) {
        throw new Error('Do not infer closures during discovery');
      }
      if (!await store.publish(key, token, {directory, refreshAfter: now() + freshnessMs})) {
        return outcome('lost-lease', state.value);
      }
      return {status: 'refreshed', directory};
    } catch {
      await store.backoff(key, token, now() + DAY);
      return outcome('preserved', state.value);
    }
  } finally {
    await store.release(key, token);
  }
}

// Compatible with the app's KV client. No credentials or mutations occur on
// construction. Persist verified data without a TTL; track freshness alongside
// it so provider outages cannot erase the last working directory.
export function redisRegistryStore(redis) {
  const names = key => {
    check(key);
    const namespace = 'cardoncue:merchant-directory:v1:{' + key + '}';
    return {cache: namespace + ':verified', lease: namespace + ':lease', retry: namespace + ':retry'};
  };
  const fenced = 'if redis.call("GET", KEYS[1]) ~= ARGV[1] then return 0 end ';
  return {
    read: key => redis.get(names(key).cache),
    retryAt: async key => Number(await redis.get(names(key).retry) ?? 0),
    acquire: async (key, token, seconds) => (await redis.set(names(key).lease, token, {nx: true, ex: seconds})) === 'OK',
    reserve: async (day, max) => (await redis.eval(
      'local n=tonumber(redis.call("GET",KEYS[1]) or "0"); if n>=tonumber(ARGV[1]) then return 0 end; ' +
      'redis.call("INCR",KEYS[1]); if n==0 then redis.call("EXPIRE",KEYS[1],172800) end; return 1',
      ['cardoncue:merchant-directory:v1:budget:' + day], [max])) === 1,
    publish: async (key, token, value) => (await redis.eval(
      fenced + 'redis.call("SET",KEYS[2],ARGV[2]); redis.call("DEL",KEYS[3]); return 1',
      [names(key).lease, names(key).cache, names(key).retry], [token, JSON.stringify(value)])) === 1,
    backoff: (key, token, retryAt) => redis.eval(
      fenced + 'redis.call("SET",KEYS[2],ARGV[2],"EX",172800); return 1',
      [names(key).lease, names(key).retry], [token, retryAt]),
    release: (key, token) => redis.eval(
      fenced + 'return redis.call("DEL",KEYS[1])', [names(key).lease], [token]),
  };
}
