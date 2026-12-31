# CardOnCue development preview

Release keeps the existing local library, schema and device-only key. Debug requires an explicit launch argument to open either preview. **Use disposable installations, dedicated test accounts and made-up card data only.** The app does not import a real library into a preview.

| Launch argument in Debug | Isolation and transport |
| --- | --- |
| None | Normal local library. Replication is off. |
| `--cardoncue-sealed-preview` | V2. Separate local store, local key, journal, account binding and private development zone. The app seals the card and authenticates deletions before using the encrypted record field. |
| `--cardoncue-icloud-preview` | Legacy V1 compatibility only. Uses its existing test store, device key, private zone and CloudKit encrypted record field. It lacks V2 writer keys and explicit deletion markers. |

Use one flag at a time. On iOS, demo and motion fixtures take priority and use memory-only storage. Release ignores both preview arguments. Do not combine a preview with a demo session.

## What V2 protects

Every writer creates a random ID and a 256-bit key in a separate [synchronizable Keychain item](https://developer.apple.com/documentation/security/ksecattrsynchronizable). The query includes the account hash and writer ID. Creation never replaces an existing item. The device-only library key stays local. AES-GCM binds each envelope to the version, account, record ID, writer ID and deletion state. The record ID, writer ID, version and deletion flag are outside the sealed contents. Shared access and recovery of these keys still require signed tests.

Before each conditional write, an encrypted journal saves the intended fingerprint or deletion atomically. After interruption, a matching server result acknowledges only that write. The next pass compares any subsequent local edit with that result. A missing writer key defers the complete pull. A missing confirmed record, required journal or account match stops reconciliation. Conflicts keep local work. The app has no manual conflict resolution screen yet.

A V2 deletion saves a marker in the same SwiftData transaction as the local removal. A missing row alone cannot delete the remote card. An incoming deletion that would discard a local attachment stays in conflict. V1 keeps its historical deletion behavior. Its journal replaces previous preview defaults, so avoid downgrading an installation.

The preview transfers card identity, code, tags, scalar icons, private card pins and supported metadata. Imported draft tokens, legacy reporting IDs and reminder consent stay on each device. A new card, changed reminder pin or changed merchant identity arrives with reminders off. Original and enhanced photos, file-backed icons, drawings, independent saved places and local OCR state remain outside this transport. The old preview may still contain historic metadata. This change does no remote cleanup.

## Local proof

Run `bash scripts/check-card-replicas.sh` and `bash scripts/check-card-cloud-preview.sh` on a Mac with the installed Swift SDK. The first script creates an old-schema temporary store in a separate process. It stages a closed copy, opens that copy with the V2 schema and exercises the same merge code the foreground preview uses. Only the transport and writer key store are test doubles. The original fixture is reopened independently. This experiment does not provide an in-app migration.

## Signed acceptance still required

1. When signed development testing is authorized, verify the development container `iCloud.com.cardoncue.app`, matching application identifiers and Keychain access for every participating product. Keep held platforms on hold. Launch V2 and confirm the banner **iCloud preview V2 · Synthetic cards only** before entering anything.
2. Add a dummy QR card such as `000PREVIEW42` offline. Reconnect and foreground two devices on the same test account. Verify identity, leading zeros, tags, icon, pins, and local consent. Exercise two writers, delayed key access, restart after a lost response, edit during upload, archive, restore, delete and divergent edits. A completed foreground pass covers only supported fields.
3. Check offline reopening, lock and unlock, disabled iCloud, fresh installation and account change. A second test account must receive no records from the first. Verify the original test library and key survive every retry. Account switching must pause replication. This preview does not hide already stored local cards on sign-out.
4. Complete the [release gate](ICLOUD-SYNC-RELEASE-GATE.md) separately. The preview scans its whole zone and has no production schema, attachment migration, recovery workflow or signed platform evidence.
