# CardOnCue iCloud release gate

Version 1.0 is not ready for review until iPhone, iPad, Mac and Vision Pro on the same Apple Account automatically see and can use the same saved cards. Local creation, display and editing must still work offline. A running app with a local library is not proof of iCloud availability.

## Migration and sync

- Keep the existing local store and its device-only key intact. Do not point the existing store at CloudKit or overwrite its key as a shortcut. Start with a separate private sync zone and a local outbox.
- An account-scoped key with a version and identifier must be recoverable by the other signed app targets. Verify shared Keychain access and protected synchronization on all supported devices, including visionOS, before relying on it. Test two devices provisioning while offline: do not let them race to overwrite a single key. Keep and resolve keys by ID; an envelope received before its key is recoverable/pending, not corrupt or empty. Handle iCloud disabled, lock, sign-out, and account changes without mixing records or deleting the local copy.
- Decrypt legacy card data on the original device and seal a copy for sync. Keep the original until rereading the synced copy from an independent device succeeds; make interrupted import idempotent by stable card identity. Use never-real test barcodes and preserve leading zeros. No plaintext barcodes in sync records or logs.
- Include user-visible card fields, icons/attachments where supported, and private saved branch pins. Keep device permission state, local notification schedule and pending share inbox local. Downloaded records must not overwrite an unpushed local edit. Exercise archive and restore, deletion and concurrent offline edits without resurrection; do not assume timestamp-only conflicts are sufficient.
- Distinguish queued, synced, waiting for key and iCloud unavailable. Retain working offline access and retry on next foreground session. Use only development iCloud test data until migration and signed-device QA pass. Do not publish the production schema or submit from a local-only build.

## Release acceptance

1. Signed iPhone and iPad, Mac, and Vision Pro load the correct private iCloud account and use the same card library. Test same-account and separate-account behavior.
2. Create on iPhone offline, reconnect, then open the exact barcode on all companions. Add and edit from Mac and Vision Pro; verify the iPhone and iPad reflect both without manual sync. Verify code edits, icons, manual/imported cards and archive/restore.
3. Verify two offline edits, key arriving after data, fresh install, interruption and duplicate avoidance, locked device, iCloud disabled, and switching accounts. Never change or inspect real account data for test evidence.
4. Verify signed Photos Share import and show the release's real device screenshots. Review the public privacy policy and App Store answers against actual network destinations.

## Repeatable local evidence

Run these checks from the repository root with installed Apple SDKs. They use synthetic cards. The [isolated preview](CARD-CLOUD-PREVIEW.md) remains separate from production acceptance.

| Command | Coverage |
| --- | --- |
| `bash scripts/check-card-replicas.sh` | Six launch modes and 47 assertions on temporary SwiftData stores. Includes upgrading a closed copy of the three-model schema, independent writers, delayed keys, interrupted writes, account change, attachment protection, explicit deletions, store loss and stale records. The network and synchronizable keys use test doubles. |
| `bash scripts/check-card-cloud-preview.sh` | 14 merge cases, three journal processes and 45 snapshot checks with a host storage adapter. Includes scalar icons, invalid paths, private pins and device consent. |
| `bash scripts/check-offline-card-storage.sh` | Eight processes exercise saved cards, copy and retry with independent keys, Watch snapshots, and interruption between Share save and cleanup. |
| `bash scripts/check-card-ocr.sh` | 24 checks with synthetic text through the local parser, segment detector and rapid save rules. No Vision inference, location service or model runs. |
| `bash scripts/check-camera-frames.sh` | Frame selection and mapping between AVFoundation and Vision on synthetic inputs. |
| `python3 scripts/check-camera-permission-copy.py` | Localized camera prompt presence, Xcode references and iPad orientation declarations. |
| `bash scripts/check-card-privacy.sh` and `bash scripts/check-card-api-url.sh` | Private pin call sites, intercepted directory and feedback requests, URL construction and validation. |
| `python3 scripts/check-card-sdks.py --watch-modules <watch-products-directory>` | Serial SDK typechecking of five targets and additional Debug checks for all three cloud targets. Requires an existing watchOS QRCodeGenerator module. No archive, link, packaging or signing. |

Compile `scripts/CardSyncEnvelopeChecks.swift` with `xcrun swiftc -parse-as-library` to a temporary executable and run it for nine historical prototype assertions. The V2 checks above exercise the current implementation.

Keep Release local until signed continuity, account isolation, attachment support, key recovery, migration of existing libraries and schema provisioning pass. Verify the exact signed candidate separately.

References: [SwiftData and CloudKit](https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices), [synchronizable Keychain items](https://developer.apple.com/documentation/security/ksecattrsynchronizable).
