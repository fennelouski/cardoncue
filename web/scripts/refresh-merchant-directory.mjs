import { readFile } from 'node:fs/promises';
import { PILOT_KEY, openAITransport, verifiedPilotDirectory } from '../lib/merchant-directory/discovery.mjs';
import { redisRegistryStore, refreshDirectory } from '../lib/merchant-directory/registry.mjs';

async function run() {
  const [operation, snapshotPath, ...extra] = process.argv.slice(2);
  if (process.env.CARDONCUE_DIRECTORY_ALLOW_LIVE !== 'true' ||
      operation !== '--publish-reviewed' || !snapshotPath || extra.length) {
    throw new Error('Disabled. Configure approved live access and an independently reviewed snapshot before publishing.');
  }
  const dailyBudget = Number(process.env.CARDONCUE_DIRECTORY_DAILY_BUDGET ?? 0);
  if (!Number.isInteger(dailyBudget) || dailyBudget < 1 || dailyBudget > 20 ||
      !process.env.OPENAI_API_KEY || !process.env.CARDONCUE_DIRECTORY_MODEL) {
    throw new Error('An approved positive budget and server-side provider configuration are required.');
  }
  const snapshotBytes = await readFile(snapshotPath);
  if (snapshotBytes.length > 32_768) throw new Error('Reviewed pilot snapshot is too large');
  const snapshot = verifiedPilotDirectory(JSON.parse(snapshotBytes.toString('utf8')));
  const { kv } = await import('@vercel/kv');
  const result = await refreshDirectory({
    store: redisRegistryStore(kv),
    key: PILOT_KEY,
    dailyBudget,
    discover: openAITransport({enabled: true, apiKey: process.env.OPENAI_API_KEY,
      model: process.env.CARDONCUE_DIRECTORY_MODEL}),
    verify: (sources, previous) => {
      const evidenced = new Set(sources.map(source => source.branchID));
      const retained = new Set((previous?.branches ?? []).map(row => JSON.stringify(row)));
      for (const row of snapshot.branches) {
        if (!retained.has(JSON.stringify(row)) && !evidenced.has(row.id)) {
          throw new Error('New or changed branch lacks matching discovery evidence');
        }
      }
      return snapshot;
    },
  });
  console.log(JSON.stringify({status: result.status, merchant: PILOT_KEY, verifiedRows: result.directory?.branches.length ?? 0}));
}

run().catch(error => {
  // Never log payloads, headers, Redis credentials or provider errors.
  console.error(error.message === 'Disabled. Configure approved live access and an independently reviewed snapshot before publishing.'
    ? error.message : 'Merchant directory refresh did not complete.');
  process.exitCode = 1;
});
