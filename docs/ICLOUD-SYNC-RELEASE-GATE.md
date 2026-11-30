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
5. This branch currently has only a synthetic migration envelope prototype: run `xcrun swiftc -parse-as-library scripts/CardSyncEnvelopeChecks.swift -o /tmp/CardSyncEnvelopeChecks` and then run that binary. It does not read Keychain or SwiftData, perform CloudKit sync, test all card fields, verify provisioning, or initialize a schema.

References: [SwiftData and CloudKit](https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices), [synchronizable Keychain items](https://developer.apple.com/documentation/security/ksecattrsynchronizable).
