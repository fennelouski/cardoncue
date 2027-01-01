# Golfmoji in the shared business and venue catalog

This extends the existing CardOnCue **shared venue directory** (`cardoncue_research.attraction_releases` / `attractions`, migration 022) and **canonical brands** (`public.brands`, migration 014). It does not create another venue identity database, duplicate normalized brand names or touch user cards, OCR, membership, account, loyalty or other private data.

Every public Golfmoji course ID maps to an immutable UUID in `venue_crosswalk`; descriptive information goes into the existing venue directory as a profile-scoped versioned release. A separate nullable `canonical_place_id` permits a future exact owner-reviewed existing place link. The optional `venue_brand_links` FK points to an existing verified canonical organization after exact owner review; two course locations with a similar name are not presumed to be the same business, and no new brand rows are automatically created. Unknown coordinates or ISO country codes remain unknown. Existing legacy attractions must still have coordinates and a country, and their prior `published_at` behavior remains untouched. New Golf profile activation uses `profile_published_at` exclusively, so the existing attraction manifest/view and old publisher remain independent.

## Reproducible first shared projection

- Source repository: `emoji-golf-scorecard`, exact immutable SHA `b63748018d3962c5fc79cb47c4a252d9dbc7575f`.
- Base source-sidecar SHA `175d97efe3f886c475afc30089e4fea89a3da512e6153054edf9c33c211fe8ef`: 11,564 venues, 600 website records, 184 public business contacts, 304 source-linked graphics.
- The separately independently reviewed, source-linked sidecar archived as `web/data/brand-catalog/golfmoji/reviewed-source-2027-01-01.json` has SHA `199805faffe702c2ba8b03b7655d22880d716fa5dec18197a8f0a0a6d8cbecbc`. Treat it as an immutable release input, not a second data-authoring catalog.
- Revision 3: 11,564 venues (9,802 golf, 1,759 mini-golf, 3 disc golf), 11,286 already recorded locations with accuracy and source/license retained, 999 official website rows, 386 public business contact rows, 517 reviewed genuine publisher source links, 0 portable rights-approved graphics, 0 automatically created canonical brands. 278 missing locations remain missing. All 11,564 source IDs are distinct and retained.
- 112 immutable shards, maximum 647 rows / 291,234 bytes, below existing 4,000-row/2 MiB limit. ODbL and Etalab identities and locations are separate cohorts from independently reviewed operator facts, retaining attribution and source/license. The original source listing does not prove opening/operation/ownership.
- Compact compatibility projection: 498,223 bytes, SHA `bf1a1908ae14268ac514318364ddfc19bbd3b5ff606b488a67e5098cba2014a0`. Expected exact manifest SHA `8f047a98876b7e279af479fbb4e9d519b385c2c9b393f4940d6d6c9cf409dc74`.

```sh
node web/scripts/prepare-golfmoji-catalog.mjs ../emoji-golf-scorecard \
  b63748018d3962c5fc79cb47c4a252d9dbc7575f /tmp/golfmoji-shared-candidate \
  3 2027-01-01 --sidecar web/data/brand-catalog/golfmoji/reviewed-source-2027-01-01.json
node --test web/tests/brand-catalog/golfmoji.test.mjs
```

The source loader runs the Git-pinned public website loader against the committed public sidecars, with no network. Do not feed user/course-request data. The optional sidecar file is an exact, full reviewed candidate, not an arbitrary untrusted URL result. Reimport a new immutable source commit and approved source sidecar for each dynamic batch; advance revision rather than mutating immutable objects. `owner-import.json` is private owner-only review/staging input; never publish it. Its graphic candidate records do not grant any usage rights. The generated `public/` tree contains only read projections, no raw personal records.

## Media rights, read contract, and safe publication

Admitted source links are the existing Golfmoji-specific publisher page/image link preview behavior, flagged `reviewed-source-link-only-not-portable`. They are not mirrored, copied or presented as a transferable licensed logo. Explicitly restricted/unknown admission candidates must be held during source review; no generic illustrations, placeholders, logos fetched from unknown providers, or unsupported fabricated fields. Portable asset approval is separate and requires explicit approved usage scope, rights evidence, a current validity period and a verified hash-addressed artifact in the already existing catalog. Only that explicit asset may be reused across apps. Preserve source/credit, honor revocations with a new revision, and do not send image candidates to unrelated apps.

Reuse existing public stockmedia media prefix `https://stockmedia.nathanfennel.com/media/cardoncue-catalog`; it already returned CORS `*`/exposed ETag for Golfmoji. Relative paths in the new manifest resolve underneath that prefix (not hostname root):

- `/api/catalog/v1/golfmoji/manifest.json` — new profile manifest only; immutable shard descriptors each contain `artifactPath`, `size`, `sha256`, `rows`, and `group`.
- `/api/catalog/v1/golfmoji/snapshots/<sha256>.json` — identity, license-cohort location, and independent official-facts shards; exact `courseID`/`venueID` join.
- `/api/catalog/v1/golfmoji/venue-details/<sha256>.json` — compact generated schema-1 `records` and `verifiedVenues` compatibility profile from shared facts.
- `/api/catalog/v1/profiles/golfmoji/venue-details.json` — optional stable compatibility pointer/body, not another authored source. Canonical readers should fetch manifest, validate digest+size, then immutable path. Hold last good projection if fetch/validation fails.

Existing publisher topology (December 7 deployment record) is versioned S3 media bucket, public CDN; use only the already-scoped media publication prefix. Upload immutable artifacts first with JSON/no-sniff legacy behavior and immutable caching, verify each actual public CDN digest and CORS, then activate the new Golf profile manifest with `max-age=0, must-revalidate` and conditional writes/versioning. If using the stable compatibility body, upload/verify the exact identical bytes before manifest activation. Do not overwrite or alter `/api/catalog/v1/manifest.json`, `/api/venue-directory/v1/attractions/manifest.json`, unrelated assets, old revisions or bucket security. Verify existing manifests unchanged and activate Golf clients only after live digest checks. No AWS execution occurs in these local scripts.

## Canonical Postgres owner synchronization (separately approved)

Migration `023_shared_catalog_golfmoji_venues.sql` is an extension to 022, not a new identity system. It keeps existing `current_attractions` view intact; Golf entries stay staged (legacy `published_at` must remain NULL). Apply only using existing owner migration path after taking/confirming an approved backup. Existing owner role should use a scoped connection to the same database, not create/print credentials or use public access. The explicitly opt-in importer requires a prepared owner JSON and `CATALOG_OWNER_DATABASE_URL`; it uses parameterized SQL, transaction/rollback and exact ID, fact and release collision checks.

```sh
# ONLY in the approved canonical owner/migration environment; not automatically executed:
# apply existing migration 023 through owner migration workflow first
node web/scripts/import-golfmoji-owner.mjs /tmp/golfmoji-shared-candidate/owner-import.json --apply-reviewed-import
```

Confirm the staged release profile, manifest SHA, 11,564 distinct source IDs/exact venue UUID joins, 11,286 source coordinates and 278 unknown, 1,018 independent fact rows, 517 candidate source links and unchanged previously published attraction view and brands. After public projection readback and owner approval, set only this Golf release's `profile_published_at=now()` by exact release revision/profile; never set `published_at` for Golf or alter legacy current-attractions. If canonical DB unavailable, public immutable projection and DB synchronization are distinct states; do not claim DB complete.

### Verification

Six unit/integration policy tests passed; candidate generation against both original and newer reviewed real source; every actual artifact digest verified by local reader, source exact count and media rights classification preserved. A disposable local PostgreSQL instance applied existing migrations 014 and 022, inserted one synthetic legacy published attraction, applied migration 023 and imported all 11,564 real public venue rows twice. Exact ID count 11,564 on both runs, 517 candidates, 278 unknown locations, zero created brand rows and unchanged one legacy attraction; Golf profile remained unactivated. No real database, AWS write, credentials or paid AI used by this source work. Local test instance was removed.

### Superseding revision 4 (source-listed website batch)

Additional independent review admitted source-listed exact venue website links. Use `reviewed-source-rev4-2027-01-01.json` (SHA `21a81bc347fd5c82a1d52df92baa23f01102055fe22133b87d4286e0ea63973a`) and revision `4` in the same prepare command, retaining previous release provenance. The source-listing evidence subtype `source-listed-website` is admitted only after exact venue review like other source links. 11,564 venues, 11,286 location records, 1,344 official websites, 555 public business contacts, 699 source-linked graphics (182 from the new subtype), zero portable-rights artwork. 112 shards still within bounds. Generated venue detail body SHA `18fed5e477024506d331d987d99cd977dc47799e981da186dd7797b8a14dee48`, 674,569 bytes; new manifest SHA `053fbd2ff96a5c8c8d94629317e5edefa337b3268bb271eeea7fa400aec8475f`. The owner importer independently verifies sibling immutable artifacts and exact row readback before any DB connection.
