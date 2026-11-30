# CardOnCue merchant directory pilot

After a user recognizes or confirms a merchant on-device, match its public merchant and market identifier to one shared directory. Do not send the card number, photo, OCR results, Apple account, or user location to directory discovery. Keep the lookup separate from private iCloud card sync.

## Test today without a lookup charge

The fixed, read-only native contract is `GET /api/v1/networks/albert-heijn/merchant-directory` (no query or request body). It returns a version 1 JSON snapshot; the same response is available offline in `web/data/merchant-directory/albert-heijn-nl.json`. No route call is needed to test the bundled data.

The pilot includes three source-checked Zoetermeer examples from the [official Albert Heijn store finder](https://www.ah.nl/winkels), keyed by stable public branch IDs. This is a sample, not the complete Netherlands chain. It has no geofence coordinates, opening-hours guarantees, or promise that a given shop accepts every AH card product. The [Bonuskaart rules](https://www.ah.nl/privacy/winkelen) distinguish card acceptance from ordinary Bonus offers: an AH To Go accepts the card, but those offers do not apply there.

From the repo root, run `node --test web/tests/merchant-directory/registry.test.mjs`. No dependencies, API credentials, production data or network are needed for those tests.

## Live path, controlled separately

- The app GET reads only a static or last-verified shared snapshot. It never starts a search. If the shared read fails, it returns the bundled sample. The shared-read switch, `CARDONCUE_DIRECTORY_READ_KV`, is off by default.
- A server job should enumerate registered merchant-market keys, not user search strings. The worker checks the shared cache first and only attempts discovery for a missing or expired snapshot. The initial supported key is `albert-heijn:NL`; the default freshness interval is 30 days. Provider or evidence failure keeps past verified rows and backs off for a day. A shared per-merchant lease with fenced writes prevents two workers from overwriting each other; a UTC-day shared budget defaults to zero.
- The [OpenAI Responses web search tool](https://developers.openai.com/api/docs/guides/tools-web-search) discovers only official public sources for that key. The configured model must support that tool. Requests limit web-search invocations and time, set `store:false`, request source metadata, and ignore prose/guesses. Deduplicate search results by official branch ID. The transport does not fetch arbitrary returned URLs.
- OpenAI search output is a candidate source list, not an inventory. Only a separately reviewed snapshot is eligible for publication. The supplied scripts can never mark a pilot complete or infer a closure merely because a lookup omitted a branch. To publish an entire chain, verify permission for a durable official or licensed feed, define its market/card coverage and allowed fields, then add feed-specific reconciliation. No automated collection of the retailer locator or bulk reuse was enabled here.
- An authorized operator can later run `node web/scripts/refresh-merchant-directory.mjs --publish-reviewed /path/to/reviewed-snapshot.json` with an explicitly configured KV environment, `CARDONCUE_DIRECTORY_ALLOW_LIVE=true`, a supported `CARDONCUE_DIRECTORY_MODEL`, a positive `CARDONCUE_DIRECTORY_DAILY_BUDGET`, and server-only `OPENAI_API_KEY`. It does not accept a card or search term. Use a dedicated non-production KV namespace/project first. No live job, schedule, API charge, production change, or database write was performed as part of this pilot.
