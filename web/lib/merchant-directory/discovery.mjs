const SOURCE_MAX = 40;
const API_URL = 'https://api.openai.com/v1/responses';
const merchant = Object.freeze({
  merchantID: 'albert-heijn',
  market: 'NL',
  domains: Object.freeze(['ah.nl']),
  officialStoreFinder: 'https://www.ah.nl/winkels',
  officialProgramRules: 'https://www.ah.nl/privacy/winkelen',
});
export const PILOT_KEY = 'albert-heijn:NL';

function requireKnown(key) {
  if (key !== PILOT_KEY) throw new Error('Merchant and market are not registered');
  return merchant;
}

function safeSource(raw, domains) {
  if (typeof raw !== 'string' || raw.length > 1024) return null;
  let url;
  try { url = new URL(raw); } catch { return null; }
  if (url.protocol !== 'https:' || url.username || url.password || url.port ||
      !domains.some(domain => url.hostname === domain || url.hostname === 'www.' + domain)) return null;
  const branch = /^\/winkels\/nederland\/[a-z0-9%-]+\/[a-z0-9%-]+\/(\d+)\/?$/.exec(url.pathname);
  const shortBranch = /^\/winkel\/(\d+)\/?$/.exec(url.pathname);
  if (!branch && !shortBranch && !['/winkels', '/privacy/winkelen', '/klantenservice/ah-bonus/bonuskaart'].includes(url.pathname)) return null;
  url.search = '';
  url.hash = '';
  return { url: url.href, branchID: (branch || shortBranch)?.[1] ?? null };
}

// Trust provider tool-source metadata only as a candidate URL list. Do not
// interpret the model's prose or derived addresses as verified directory rows.
export function candidateSources(key, response) {
  const profile = requireKnown(key);
  if (response?.status !== 'completed' || !Array.isArray(response.output)) throw new Error('Discovery did not complete');
  const seen = new Set();
  const sources = [];
  for (const entry of response.output) {
    if (entry?.type !== 'web_search_call' || entry.status !== 'completed' || !Array.isArray(entry.action?.sources)) continue;
    for (const entrySource of entry.action.sources) {
      const source = safeSource(entrySource?.url, profile.domains);
      if (!source) continue;
      const identity = source.branchID ? 'branch:' + source.branchID : source.url;
      if (seen.has(identity)) continue;
      seen.add(identity);
      sources.push(source);
      if (sources.length >= SOURCE_MAX) return sources;
    }
  }
  return sources;
}

export function discoveryRequest(key, model) {
  const profile = requireKnown(key);
  if (typeof model !== 'string' || !/^[a-z0-9][a-z0-9._-]{0,79}$/i.test(model)) throw new Error('A supported Responses web-search model must be configured');
  return {
    model,
    store: false,
    max_output_tokens: 1200,
    max_tool_calls: 2,
    tool_choice: 'required',
    tools: [{type: 'web_search', filters: {allowed_domains: [...profile.domains]}}],
    include: ['web_search_call.action.sources'],
    input: 'Find official Albert Heijn Netherlands store directory and Bonuskaart acceptance sources. ' +
      'Use only retailer-owned public pages. Start with ' + profile.officialStoreFinder + ' and ' + profile.officialProgramRules + '. ' +
      'Return candidate branch pages for Zoetermeer and current program-rule sources, not facts inferred from unrelated merchants. ' +
      'Do not claim this sample represents every branch.'
  };
}

// Admin/worker only, never wired to a public request. Disabled unless the
// approved caller explicitly enables it and supplies server-side config.
export function openAITransport({ enabled = false, apiKey, model, fetcher = fetch }) {
  return async function discover(key) {
    requireKnown(key);
    if (!enabled || !apiKey) throw new Error('Live merchant discovery is disabled');
    const response = await fetcher(API_URL, {
      method: 'POST',
      redirect: 'error',
      cache: 'no-store',
      headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + apiKey },
      body: JSON.stringify(discoveryRequest(key, model)),
      signal: AbortSignal.timeout(15000),
    });
    if (!response.ok) throw new Error('Discovery provider failed');
    return candidateSources(key, await response.json());
  };
}

function validCalendarDate(value) {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const time = Date.parse(value);
  return Number.isFinite(time) && new Date(time).toISOString().slice(0, 10) === value;
}

// Publication accepts only a reviewed pilot snapshot. Never pass a model
// response directly here. Rebuild the shape so unknown fields cannot leak.
export function verifiedPilotDirectory(value) {
  if (value?.schemaVersion !== 1 || value.merchantID !== merchant.merchantID ||
      value.market !== merchant.market || value.programID !== 'ah-bonuskaart' ||
      value.coverage !== 'sample' || !validCalendarDate(value.sourceCheckedOn) ||
      !Array.isArray(value.branches) || value.branches.length === 0 || value.branches.length > SOURCE_MAX ||
      !Array.isArray(value.rules) || value.rules.length !== 3) throw new Error('Invalid or incomplete verified pilot');
  const ids = new Set();
  const formats = new Set(['supermarket', 'xl', 'to-go']);
  const branches = value.branches.map(row => {
    const source = safeSource(row?.sourceURL, merchant.domains);
    if (!source?.branchID || row.id !== source.branchID || ids.has(row.id) || !formats.has(row.format) ||
        typeof row.label !== 'string' || !row.label.trim() || row.label.length > 100 ||
        typeof row.city !== 'string' || !row.city.trim() || row.city.length > 80) throw new Error('Invalid verified branch row');
    ids.add(row.id);
    return {id: row.id, label: row.label, city: row.city, sourceURL: source.url, format: row.format};
  });
  const rules = value.rules.map(rule => {
    if (!formats.delete(rule?.format) || typeof rule.cardAccepted !== 'boolean' ||
        typeof rule.ordinaryBonusOffers !== 'boolean' || (!rule.cardAccepted && rule.ordinaryBonusOffers) ||
        rule.sourceURL !== merchant.officialProgramRules) throw new Error('Invalid verified program rule');
    return {format: rule.format, cardAccepted: rule.cardAccepted, ordinaryBonusOffers: rule.ordinaryBonusOffers, sourceURL: rule.sourceURL};
  });
  return {schemaVersion: 1, merchantID: merchant.merchantID, market: merchant.market,
    programID: 'ah-bonuskaart', coverage: 'sample', sourceCheckedOn: value.sourceCheckedOn, branches, rules};
}
