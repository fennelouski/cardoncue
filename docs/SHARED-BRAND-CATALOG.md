# Shared brand catalog

**One database, many readers.** Keep the existing CardOnCue Postgres `brands` registry (migration 014) as the canonical store rather than creating another database now. Put write access behind one catalog owner/editor and keep each app a read-only, opt-in consumer. CardOnCue is the first adopter. “Shared” means one authoritative set of public facts and stable IDs; it does not mean all apps install the whole catalog or share user records.

## What we already have

- Existing `brands.id` UUIDs are good stable IDs. Normalized `name` currently has global uniqueness; it isn't suitable as a cross-market alias key. Preserve UUIDs and old names for compatibility.
- The existing dynamic `/api/v1/brands/snapshot` generates a new timestamp per request and caps the number of rows. It's not an immutable, verifiable revision. Leave it intact while migrating clients.
- CardOnCue already bundles a 105-entry snapshot with an offline Swift reader. Its dictionaries can overwrite normalized alias collisions, and the current backend resolver can insert unverified logo-provider records. Neither path should publish directly to the shared catalog.
- The Albert Heijn branch pilot is a separate directory keyed to issuer/program/market. Map its existing `albert-heijn` identifier to the canonical UUID; do not merge store locations or Bonuskaart acceptance into the brand row.

## Migration and ownership

1. **Inventory and crosswalk.** Catalog maintainers export current public rows and map retained records to their UUIDs. Add market assignments, official public domains and reviewed aliases; quarantine ambiguous matches, private/customer-specific strings, unknown sources, and undisclosed asset rights. Do not infer market or identity from a domain suffix alone.
2. **Separate entities within the same store.** Add catalog-reviewed aliases, markets, domains, and assets linked to the brand UUID. Store alias labels with explicit market or global scope; allow genuine collisions in the canonical data and refuse automatic resolution when ambiguous. A market-specific exact match takes priority over a global match. Keep branches, services, and loyalty programs separately keyed by UUID + market and app where appropriate. Record redirects for merged IDs and preserve them permanently; never recycle IDs.
3. **Publish a reviewed read-only projection.** Propose `/api/catalog/v1/manifest.json` and immutable snapshot URLs, partitioned by app profile and market to keep them small. Manifest lists schema version, monotonic revision, market/profile, artifact path, payload size, and SHA-256; keep revision independent of time-of-request. Snapshot contains only stable IDs, display labels, approved aliases/domains, and optional rights-cleared asset references; supports opaque ETag and conditional fetch. Publisher uses a stable sort, validates uniqueness of IDs, and publishes manifest only after artifacts are present. Retain prior snapshots for publisher rollback via a newer manifest revision. Apps keep bundled/last-known-good snapshots when offline, if validation fails, or if schema is unknown; publish snapshots over HTTPS and enforce size and schema at install.
4. **Pilot without a flag day.** CardOnCue adds opt-in resolution alongside legacy lookup, compares reviewed fixture matches offline, then makes the new reader first; old saved cards still resolve by existing data. Promote the versioned contract to other apps only as each actually needs merchants. No API credentials in clients. Use a local fallback initial/placeholder when no eligible logo exists.
5. **Review and revalidate.** Discover candidates only from approved public merchant inputs in a bounded server-side worker. Cache by brand UUID and market, revalidate domains/provenance on an initial 90-day review window, and place failed checks in a moderation queue without removing the last verified facts. Asset revocations are an exception: publish an urgent revision without that asset and honor its validity limit in old clients. Apps may link to official pages, not fetch arbitrary remote favicon URLs as a shared data strategy.

For every asset retain source URL, captured/checked date, provider and rights basis, allowed app and market scope, any expiry, and attribution. Treat a provider response, public logo, or website favicon as evidence of identity, not permission to reproduce the logo. Ship or mirror only assets approved for that use; keep the identity row usable without an asset. Verify rights before treating current `logo_url` values as portable.

**Privacy boundary:** No personal cards, scanned images, barcodes, OCR, user labels, locations/history, account or loyalty numbers, or iCloud records enter the catalog. Clients resolve locally against downloaded public data, not by sending live lookup inputs to a cross-app endpoint. Separate the app's private iCloud store and the public catalog structurally, not just with visibility flags.

The new `web/lib/brand-catalog/aliases.mjs` helper is a deterministic prototype (no network/database), checked by `node --test web/tests/brand-catalog/aliases.test.mjs`. No existing catalog route, database, or consumer has been migrated here.

## Projection prototype

`web/lib/brand-catalog/projection.mjs` accepts pre-selected, reviewed public rows and returns snapshot bytes plus manifest data without reading a database, fetching URLs, or writing files. Shapes are allowlisted; unexpected keys, duplicate UUIDs, same-scope aliases claimed by multiple brands, and unapproved or expired assets fail publication. A scoped alias can override a global alias, and aliases from another market are not emitted. Assets require recorded review date, future expiry, and explicit market/profile approval. URL validation is syntactic and does not itself verify ownership or usage rights.

Optional appearance fields are curated app-use hints rather than official branding claims: an sRGB accent foreground/background pair with at least 4.5:1 contrast, one allowlisted generic glyph role, and one system typography token. The tested contrast is for the supplied pair only; apps still own accessible layout, dynamic color behavior, and VoiceOver labels.

Snapshot bytes sort rows by canonical ID and de-duplicate/sort normalized scoped aliases. Their digest drives the artifact URL and ETag; review date and monotonic publication revision stay in the manifest. A rollback can reference prior content with a higher revision, provided it still passes current rights and schema checks. The prototype checks the shape of the revision, not publisher history. Integration still needs reviewed-data selection and provenance checks (including ensuring no private information was placed in allowed fields), transaction-safe artifact publication, a payload-size bound, rollback authorization and client verification. No live route or database was changed.

## Server integration (local)

Two same-origin GET routes now serve the versioned contract. The manifest at `/api/catalog/v1/manifest.json` revalidates on every use; its HTTP ETag identifies manifest bytes, distinct from the manifest's `etag` for the artifact. The artifact path is digest-addressed and immutable; unknown artifact names return 404. Both are narrowly allowed through auth middleware, have no request-derived lookup, read no DB at request time, and call no providers. Request query strings are rejected on recognized routes. Publication accepts at most 500 brands, 50 supplied aliases per brand and 512 KiB per snapshot. Current checked-in NL artifact is deliberately an empty public baseline: no existing canonical identity was verified for publication in this checkout. An empty baseline does not imply there are no brands in the canonical database.

To prepare actual data, use a read-only authorized export of only the canonical identity columns for the reviewed UUIDs (`SELECT id, display_name, verified FROM brands WHERE verified IS TRUE AND id = ANY($1::uuid[])`). Independently review public domain, aliases and optional styling/asset overlay against official evidence. Put rows in a JSON array; overlay JSON takes `{profile,market,reviewedOn,manifestRevision,reviewedRows:[{id,aliases,...}]` (and optional `rollbackOf`). Then run `node web/scripts/prepare-brand-catalog.mjs canonical-export.json reviewed-overlay.json > candidate.json`. The CLI never connects to the DB or publishes; copy a reviewed, validated candidate into the application through a normal code review. Preserve previous immutable artifact entries in the serving list (or immutable object storage) when advancing the manifest. Clients should check asset expiry at display time and honor removal from newer verified manifests; cached bytes alone do not establish current rights.

The deterministic server tests cover validators, immutable byte hashes, unknown artifacts, canonical identity checks, and private-field rejection. Production still needs authorized source export and rights review, a durable publication/rollback process, deployment, and end-to-end verification.

## Native pilot

The CardOnCue iPhone/iPad, Mac and visionOS source uses the same native reader and style policy. On launch it requests the fixed NL/CardOnCue manifest from the existing first-party origin, at most once every six hours. It rejects redirects, oversized responses, unknown scope/schema, path/hash/size mismatches, non-increasing revisions and conflicting aliases. It keeps the last valid revision offline and never sends a card name or number to the catalog. Built-in Albert Heijn/Lidl accents and system symbols work before the first publication; these are app styling, not copied wordmarks or official fonts. Their palette direction is based on the merchant's own [Albert Heijn](https://www.ah.nl/klimaat) and [Lidl](https://corporate.lidl.nl/) material. Unknown cards keep a neutral/category treatment. Existing local icon selections remain usable where their assets are available. Approved-asset metadata is projected but the app does not fetch or display catalog logo assets yet.

Run `NODE=/path/to/node bash scripts/check-brand-catalog-wire.sh` to exercise the actual Swift reader against JS-generated manifest/artifact bytes (the empty baseline and a non-merchant test fixture). Production still requires an authorized validated export against the existing database, reviewed rows, and an explicit deployment/read-back; there is no second database.

## Serving reviewed artwork

The native pilot's logo loader expects an anonymous same-origin raster response at
`https://cardoncue.nathanfennel.com/api/catalog/v1/assets/<asset>.png`
(or JPEG/WebP). It does not follow redirects or fetch issuer/provider URLs.
The server serves only digest-verified, at-most-256-KiB raster bytes explicitly
referenced by the **current** reviewed catalog and only during the reference's
validity window. Prior snapshots remain immutable but do not authorize serving
withdrawn artwork. The separate server-side `approved-artwork.json` registry
stores basename keys mapped to `{base64, sha256}`; the native target never
includes that registry. Do not add an entry without first verifying a real
decode, recording issuer source/provenance, permission, reviewed date/scope and
expiry, and matching to a verified canonical ID. Example format is exercised
with a synthetic image only in the test suite. Keep the registry and catalog
reference in one backend revision.

Existing app builds read the NL manifest only. An issuer's location and alias
scope are different: genuinely unambiguous reviewed issuer labels may be global
aliases if the corresponding public projection explicitly approves that scope,
but don't assign a US scoped alias to NL or infer issuer from a generic label.
Chuck E. Cheese's published trademark policy expressly requires prior written
commercial authorization. The Elitch Gardens press kit and park guide establish
identity, not app redistribution permission. Don't treat a generic Louisville
card label as Louisville Public Library, Colorado without more evidence.

On deploy, verify the published manifest revision and SHA-256 of its snapshot;
fetch each current asset path with the same unauthenticated HTTPS request the
app uses, verify no redirect, supported image content type, digest, real image
decode and mobile-size appearance. The checked-in registry stays empty pending
eligible assets. No catalog/DB mutation is implied by adding the serving route.

## One catalog, not one per country

The current reader uses /api/catalog/v1/manifests/global.json on the same
CardOnCue backend, with a single public GLOBAL snapshot for Dutch, US and future
verified issuers. Country on a reviewed alias is provenance only. Colliding
unqualified names are omitted from the alias index; use specific approved issuer
labels. Devices do not send their location, card identity, or account to lookup
brands. Only artwork approved for the full shared audience is eligible to be
served by this snapshot; unpublished or expired files remain unavailable.

CardOnCue's existing Postgres brands table is the sole identity registry. The
website admin's bridge manages those same canonical IDs; it does not create a
separate catalog. The new read-only prepare-shared-brand-catalog.mjs script uses
the same POSTGRES_URL configuration and one bounded, parameterized query over
verified exact IDs. It prepares a public release artifact only, with no private
fields, database writes or publication. This artifact is a delivery/cache format,
not a separately editable database. The historical NL endpoint is a frozen
compatibility response for older installed builds. Do not add a separate US
feed/database, seed records by hand in output, or merge private iCloud wallets.
Real data still requires reviewed canonical matches and approved source assets.
