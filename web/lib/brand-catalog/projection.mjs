import { createHash } from 'node:crypto';
import { normalizeBrandAlias } from './aliases.mjs';

const glyphs = new Set(['shopping-bag', 'gift', 'book', 'coffee', 'ticket', 'game-controller']);
const typography = new Set(['system', 'system-rounded', 'system-serif', 'system-monospace']);
const requiredHost = /^(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$/;
const sorted = (a, b) => a < b ? -1 : a > b ? 1 : 0;

function check(condition, message) {
  if (!condition) throw new TypeError(message);
}
function only(value, keys, scope) {
  check(value && typeof value === 'object' && !Array.isArray(value), scope + ': expected object');
  check(Object.keys(value).every(key => keys.includes(key)), scope + ': unexpected field');
}
function label(value) {
  check(typeof value === 'string' && value.trim() && value.length <= 100 && !/\p{Cc}/u.test(value), 'invalid public label');
  return value.trim();
}
function date(value) {
  check(typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value), 'invalid date');
  const parsed = new Date(value);
  check(Number.isFinite(+parsed) && parsed.toISOString().slice(0, 10) === value, 'invalid date');
  return value;
}
function publicURL(value) {
  const url = new URL(value);
  check(url.protocol === 'https:' && requiredHost.test(url.hostname) &&
    !url.username && !url.password && !url.port && !url.search && !url.hash, 'invalid asset URL');
  return url.href;
}
function luminance(hex) {
  check(typeof hex === 'string' && /^#[0-9A-Fa-f]{6}$/.test(hex), 'invalid accent');
  const channels = [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16) / 255)
    .map(channel => channel <= 0.04045 ? channel / 12.92 : ((channel + 0.055) / 1.055) ** 2.4);
  return channels[0] * .2126 + channels[1] * .7152 + channels[2] * .0722;
}
function appearance(value) {
  only(value, ['accent', 'glyphRole', 'typographyToken'], 'appearance');
  const result = {};
  if ('accent' in value) {
    only(value.accent, ['background', 'foreground'], 'accent');
    const lum = [luminance(value.accent.background), luminance(value.accent.foreground)];
    check((Math.max(...lum) + .05) / (Math.min(...lum) + .05) >= 4.5, 'accent contrast below 4.5:1');
    result.accent = { background: value.accent.background.toUpperCase(), foreground: value.accent.foreground.toUpperCase() };
  }
  if ('glyphRole' in value) {
    check(glyphs.has(value.glyphRole), 'unknown glyph role');
    result.glyphRole = value.glyphRole;
  }
  if ('typographyToken' in value) {
    check(typography.has(value.typographyToken), 'unknown system typography token');
    result.typographyToken = value.typographyToken;
  }
  return result;
}
function asset(value, options) {
  only(value, ['url', 'sourceURL', 'rights', 'checkedOn', 'expiresOn', 'markets', 'profiles', 'attribution'], 'asset');
  const { market, profile, reviewedOn } = options;
  check(value.rights === 'approved' && Array.isArray(value.markets) && Array.isArray(value.profiles) &&
    value.markets.includes(market) && value.profiles.includes(profile), 'asset rights not confirmed for this projection');
  check(date(value.checkedOn) <= reviewedOn && date(value.expiresOn) > reviewedOn, 'asset not current');
  const result = { url: publicURL(value.url), sourceURL: publicURL(value.sourceURL), checkedOn: value.checkedOn, expiresOn: value.expiresOn };
  if ('attribution' in value) result.attribution = label(value.attribution);
  return result;
}

/** Caller supplies reviewed, profile/market-selected public rows. No discovery or side effects. */
export function projectBrandCatalog(rows, options) {
  only(options, ['market', 'profile', 'reviewedOn', 'manifestRevision', 'rollbackOf'], 'projection options');
  const { market, profile, reviewedOn, manifestRevision, rollbackOf } = options;
  check(typeof market === 'string' && (market === 'GLOBAL' || /^[A-Z]{2}$/.test(market)), 'invalid market');
  check(typeof profile === 'string' && /^[a-z][a-z0-9-]{0,49}$/.test(profile), 'invalid profile');
  date(reviewedOn);
  check(Number.isSafeInteger(manifestRevision) && manifestRevision > 0, 'invalid manifest revision');
  if (rollbackOf !== undefined) check(Number.isSafeInteger(rollbackOf) && rollbackOf > 0 && rollbackOf < manifestRevision, 'invalid rollback revision');
  const ids = new Set();
  const owners = new Map();
  const sharedOwners = new Map();
  const brands = rows.map(row => {
    only(row, ['id', 'displayName', 'domain', 'aliases', 'appearance', 'asset', 'publishDisplayNameAlias'], 'brand');
    check(typeof row.id === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(row.id) && !ids.has(row.id), 'invalid or duplicate canonical ID');
    ids.add(row.id);
    const displayName = label(row.displayName);
    const result = { id: row.id, displayName };
    if ('domain' in row) {
      check(typeof row.domain === 'string' && requiredHost.test(row.domain), 'invalid official domain');
      result.domain = row.domain;
    }
    check(Array.isArray(row.aliases), 'invalid aliases');
    const aliases = new Set();
    for (const record of row.aliases) {
      only(record, ['label', 'market'], 'alias');
      check(record.market === null || (typeof record.market === 'string' && /^[A-Z]{2}$/.test(record.market)), 'invalid alias market');
      const key = normalizeBrandAlias(label(record.label));
      if (market !== 'GLOBAL' && record.market !== null && record.market !== market) continue;
      aliases.add(JSON.stringify({ label: key, market: record.market }));
    }
    check(row.publishDisplayNameAlias === undefined || typeof row.publishDisplayNameAlias === 'boolean', 'invalid display alias policy');
    if (row.publishDisplayNameAlias !== false) {
      aliases.add(JSON.stringify({ label: normalizeBrandAlias(displayName), market: market === "GLOBAL" ? null : market }));
    } else {
      check(aliases.size > 0 &&
        ![...aliases].some(value => normalizeBrandAlias(displayName) === JSON.parse(value).label),
      'qualified aliases required when display name is ambiguous');
    }
    result.aliases = [...aliases].sort(sorted).map(value => JSON.parse(value));
    for (const alias of result.aliases) {
      if (market === 'GLOBAL') {
        const ids = sharedOwners.get(alias.label) ?? new Set();
        ids.add(row.id);
        sharedOwners.set(alias.label, ids);
      } else {
        const key = JSON.stringify(alias);
        check(!owners.has(key) || owners.get(key) === row.id, 'ambiguous public alias');
        owners.set(key, row.id);
      }
    }
    if ('appearance' in row) result.appearance = appearance(row.appearance);
    if ('asset' in row) result.asset = asset(row.asset, options);
    return result;
  }).sort((a, b) => sorted(a.id, b.id));
  if (market === 'GLOBAL') {
    // Without an issuer-qualified label, two UUIDs must never compete for one match.
    for (const row of brands) row.aliases = row.aliases.filter(alias => sharedOwners.get(alias.label)?.size === 1);
  }
  const bytes = Buffer.from(JSON.stringify({ schemaVersion: 1, market, profile, brands }) + '\n');
  const sha256 = createHash('sha256').update(bytes).digest('hex');
  const manifest = {
    schemaVersion: 1, revision: manifestRevision, market, profile, reviewedOn,
    artifactPath: `/api/catalog/v1/snapshots/${profile}/${market}/${sha256}.json`,
    size: bytes.length, sha256, etag: `"${sha256}"`,
    ...(rollbackOf === undefined ? {} : { rollbackOf })
  };
  return { bytes, manifest };
}
