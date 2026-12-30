# Shared brand catalog

**One database, many readers.** Keep the existing CardOnCue Postgres `brands` registry (migration 014) as the canonical store rather than creating another database now. Put write access behind one catalog owner/editor and keep each app a read-only, opt-in consumer. CardOnCue is the first adopter. “Shared” means one authoritative set of public facts and stable IDs; it does not mean all apps install the whole catalog or share user records.

## What we already have

- Existing `brands.id` UUIDs are good stable IDs. Normalized `name` currently has global uniqueness; it isn't suitable as a cross-market alias key. Preserve UUIDs and old names for compatibility.
- The existing dynamic `/api/v1/brands/snapshot` generates a new timestamp per request and caps the number of rows. It's not an immutable, verifiable revision. Leave it intact while migrating clients.
- The legacy 105-entry registry snapshot is server-side input for public appearance profiles. The backend resolver can insert unverified logo-provider records, so those records require review before publication.
- The Albert Heijn branch pilot is a separate directory keyed to issuer/program/market. Map its existing `albert-heijn` identifier to the canonical UUID; do not merge store locations or Bonuskaart acceptance into the brand row.

## Migration and ownership

1. **Inventory and crosswalk.** Catalog maintainers export current public rows and map retained records to their UUIDs. Add market assignments, official public domains and reviewed aliases; quarantine ambiguous matches, private/customer-specific strings, unknown sources, and undisclosed asset rights. Do not infer market or identity from a domain suffix alone.
2. **Separate entities within the same store.** Add catalog-reviewed aliases, markets, domains, and assets linked to the brand UUID. Store alias labels with explicit market or global scope; allow genuine collisions in the canonical data and refuse automatic resolution when ambiguous. A market-specific exact match takes priority over a global match. Keep branches, services, and loyalty programs separately keyed by UUID + market and app where appropriate. Record redirects for merged IDs and preserve them permanently; never recycle IDs.
3. **Publish a reviewed read-only projection.** Use `/api/catalog/v1/manifest.json` and immutable snapshot URLs, partitioned by app profile and market. The manifest gives the schema version, monotonic revision, market/profile, artifact path, payload size, and SHA-256. The publisher validates uniqueness and publishes the manifest after all referenced files. Retain prior snapshots for rollback through a newer manifest revision. Apps keep the last validated server snapshot when offline or when validation fails.
4. **Adopt the reviewed reader.** CardOnCue resolves existing saved cards against downloaded reviewed records. Promote the versioned contract to other apps as they need merchants. Automatic merchant artwork appears when the reader has an approved logo.
5. **Review and revalidate.** Discover candidates only from approved public merchant inputs in a bounded server-side worker. Cache by brand UUID and market, revalidate domains/provenance on an initial 90-day review window, and place failed checks in a moderation queue without removing the last verified facts. Asset revocations are an exception: publish an urgent revision without that asset and honor its validity limit in old clients. Apps may link to official pages, not fetch arbitrary remote favicon URLs as a shared data strategy.

For every asset retain source URL, captured/checked date, provider and rights basis, allowed app and market scope, any expiry, and attribution. Treat a provider response, public logo, or website favicon as evidence of identity, not permission to reproduce the logo. Ship or mirror only assets approved for that use; keep the identity row usable without an asset. Verify rights before treating current `logo_url` values as portable.

**Privacy boundary:** No personal cards, scanned images, barcodes, OCR, user labels, locations/history, account or loyalty numbers, or iCloud records enter the catalog. Clients resolve locally against downloaded public data, not by sending live lookup inputs to a cross-app endpoint. Separate the app's private iCloud store and the public catalog structurally, not just with visibility flags.

The new `web/lib/brand-catalog/aliases.mjs` helper is a deterministic prototype (no network/database), checked by `node --test web/tests/brand-catalog/aliases.test.mjs`. No existing catalog route, database, or consumer has been migrated here.

## Projection prototype

`web/lib/brand-catalog/projection.mjs` accepts pre-selected, reviewed public rows and returns snapshot bytes plus manifest data without reading a database, fetching URLs, or writing files. Shapes are allowlisted; unexpected keys, duplicate UUIDs, same-scope aliases claimed by multiple brands, and unapproved or expired assets fail publication. A scoped alias can override a global alias, and aliases from another market are not emitted. Assets require recorded review date, future expiry, and explicit market/profile approval. URL validation is syntactic and does not itself verify ownership or usage rights.

Optional appearance fields are curated app-use hints rather than official branding claims: an sRGB accent foreground/background pair with at least 4.5:1 contrast, one allowlisted generic glyph role, and one system typography token. The tested contrast is for the supplied pair only; apps still own accessible layout, dynamic color behavior, and VoiceOver labels.

Snapshot bytes sort rows by canonical ID and de-duplicate/sort normalized scoped aliases. Their digest drives the artifact URL and ETag; review date and monotonic publication revision stay in the manifest. A rollback can reference prior content with a higher revision, provided it still passes current rights and schema checks. The prototype checks the shape of the revision, not publisher history. Integration still needs reviewed-data selection and provenance checks (including ensuring no private information was placed in allowed fields), transaction-safe artifact publication, a payload-size bound, rollback authorization and client verification. No live route or database was changed.

## Server integration (local)

The versioned manifest, snapshots, and logo assets are public GET routes. The manifest revalidates on use. The manifest's `etag` identifies the immutable snapshot. Publication accepts at most 4,000 canonical brands, 50 supplied aliases per brand, and 2 MiB per snapshot. Individual images can be up to 512 KiB and are read on demand. The first NL publication was an empty baseline.

To prepare actual data, use a read-only authorized export of only the canonical identity columns for the reviewed UUIDs (`SELECT id, display_name, verified FROM brands WHERE verified IS TRUE AND id = ANY($1::uuid[])`). Independently review public domain, aliases and optional styling/asset overlay against official evidence. Put rows in a JSON array; overlay JSON takes `{profile,market,reviewedOn,manifestRevision,reviewedRows:[{id,aliases,...}]` (and optional `rollbackOf`). Then run `node web/scripts/prepare-brand-catalog.mjs canonical-export.json reviewed-overlay.json > candidate.json`. The CLI never connects to the DB or publishes; copy a reviewed, validated candidate into the application through a normal code review. Preserve previous immutable artifact entries in the serving list (or immutable object storage) when advancing the manifest. Clients should check asset expiry at display time and honor removal from newer verified manifests; cached bytes alone do not establish current rights.

Revision 2 adds app-specific appearance profiles derived from public merchant labels. Revision 3 includes 25 reviewed issuer images and exact public domains. Profile IDs are separate from canonical brand UUIDs. The CardOnCue server routes retain revisions 1 and 2. The source evidence and review window live in `web/data/brand-catalog/reviewed-issuer-artwork.json`, and the hash-named images live in the server asset directory.

## Artwork delivery on AWS

The native catalog URL is `https://stockmedia.nathanfennel.com/media/cardoncue-catalog/api/catalog/v1/manifest.json`. It uses a reserved prefix on the existing AWS media backend. The catalog is built from the CardOnCue server sources. The CardOnCue website and API routing retain their separate deployment record.

Run `node web/scripts/publish-issuer-artwork.mjs --plan` to check the candidate and list its expected digest and image count. For an AWS release, run `node web/scripts/publish-issuer-artwork.mjs --publish` from the committed candidate. It verifies the stack and distribution, publishes immutable objects first, checks their exact bytes over HTTPS, then updates the versioned manifest conditionally. Run `node web/scripts/publish-issuer-artwork.mjs --verify` to repeat public verification. Save the resulting JSON as the deployment record. To roll back, publish an approved earlier snapshot as a higher manifest revision.

`web/scripts/collect-commons-logo-assets.py` stages raster files and source records from local, identity-checked Wikimedia Commons inventories. Run it with Python and Pillow, an output directory, and the source JSON files. It verifies eligible Commons metadata, decodes each image and writes a hash-addressed PNG. Use the provenance records when reviewing the overlay. If the reviewed overlay references logos, pass the local asset directory as the third argument to `prepare-brand-catalog.mjs`. The preparer checks every referenced image before emitting the candidate.

## Native pilot

The iPhone, iPad, Mac and visionOS apps use the same catalog reader. Matching uses public aliases and exact official hosts on the device. The reader also loads the [U.S. issuer directory](US-ISSUER-DIRECTORY.md) and can use its reviewed logos. The app verifies the snapshot and image hashes before use. Merchant and place artwork comes from the server. The build keeps the platform launcher icon and uses system symbols for generic interface controls. A user-selected custom card image stays on the device.

Run `bash scripts/check-brand-catalog-wire.sh` to exercise the Swift reader against the current and prior server artifacts and a canonical asset fixture.
