# CardOnCue — App Store Readiness: Manual Steps

This checklist distinguishes source readiness from a signed release. The app
has local-first card storage, barcode display and editing, explicit nearby
reminders, a Photos Share inbox, and native iOS/iPadOS, macOS and visionOS
targets. **V1 must not be submitted while cross-device continuity is only a
development preview**; see the [iCloud release gate](ICLOUD-SYNC-RELEASE-GATE.md).
A simulator build, source check or existing App Store record is not proof of
signed-device acceptance. No production schema, provider or submission action
is authorized by this checklist.

---

## 1. Signing & capabilities (Xcode → target “CardOnCue” → Signing & Capabilities)

- [ ] Verify the existing developer team can sign the five nested/standalone
  products: iOS host, iOS Share extension, embedded Watch app, and both
  native companion platform builds. See [offline/Share details](OFFLINE-COMPANION-AND-SHARE.md).
- [ ] Verify the single App Store Connect record uses `com.nathanfennel.CardOnCue`
  on iOS, macOS, and visionOS.
- [ ] Verify `group.com.nathanfennel.CardOnCue` on both distribution-signed
  iOS App IDs: `com.nathanfennel.CardOnCue` and `com.nathanfennel.CardOnCue.Share`.
- [ ] Test accepting an image from Photos alongside the signed versions.
  Nearby reminders are optional; verify signed-device permissions and behavior.

## 2. Cross-device continuity (release-blocking)

- [ ] Complete the existing [iCloud release gate](ICLOUD-SYNC-RELEASE-GATE.md):
  migration of existing local libraries, recovery/account isolation, offline
  edits, deletion and concurrency, and signed iPhone/iPad/Mac/Vision Pro QA.
- [ ] Development preview uses a separate database and device-local key; real
  card data must never be entered into it. Production sync remains disabled.
  Do not enable release sync or promote a schema solely from local mocks.
- [ ] Reconcile the public privacy policy, disclosures and marketing with the
  actual release network destinations and encryption model. Do not promise
  end-to-end cross-device encryption before the key and migration proof.

## 3. Export compliance (encryption)

- [x] iOS Info.plist contains `ITSAppUsesNonExemptEncryption`.
- [ ] Confirm the actual release artifacts on every platform and the App Store
  Connect export-compliance answers against
  [Apple’s export-compliance guidance](https://developer.apple.com/documentation/security/complying_with_encryption_export_regulations).
  A source key is not a legal or distribution verification.

## 4. Assets & presentation

- [ ] **App icon:** confirm `Assets.xcassets/AppIcon` has all required sizes,
  including the 1024×1024 marketing icon. (A single 1024 “any appearance” icon
  is acceptable on recent Xcode.)
- [ ] **Launch screen:** a minimal `UILaunchScreen` (AppBackground color) was
  added. Optionally design a branded one.
- [ ] **Device family:** `TARGETED_DEVICE_FAMILY = "1,2"` (iPhone **and** iPad).
  Either test + provide iPad screenshots, or set it to `1` (iPhone only) to
  avoid iPad review requirements.

## 5. App Store Connect

- [ ] Register the bundle id and **create the app record**.
- [ ] **Privacy policy URL** (required — mandatory because the app uses
  location). Host a policy page.
- [ ] **App Privacy “nutrition labels”:** inspect actual release behavior and
  current privacy policy. Core local card storage uses device-local encryption;
  the iCloud preview is not a release capability. Nearby reminder matching and
  notifications run on-device, with optional permissions. Identify every
  authenticated or unauthenticated backend call (including brand lookup,
  explicit scan feedback and public directory requests), its exact
  fields and retention. Do not claim either all data stays local or production
  CloudKit sync without the supporting evidence.
- [ ] **Screenshots** for required device sizes, description, keywords,
  category, support URL, age rating.
- [ ] **“Always” location justification:** background geofencing uses Always
  authorization. Be ready to explain it in App Review notes; the purpose
  strings are already in Info.plist.

## 6. Backend

- [ ] Confirm the production API at `https://cardoncue.nathanfennel.com/api` is
  stable (uptime, CORS, rate limiting, error handling); verify actual provider
  cutover and deployment record without assuming Vercel or AWS by date.
- [x] Source now constructs request paths and query values separately, including
  merchant names with ampersands/plus signs and nested website queries.
  API overrides require a valid HTTPS URL; Debug permits loopback HTTP only.
  Run `scripts/check-card-api-url.sh` and the native test target before release.
- [ ] Confirm the real brand-resolution and network-location endpoints with
  synthetic test identifiers; do not send real membership barcodes.
- [ ] Decide what happens when the backend is unavailable — the app degrades to
  manual entry, but verify the UX.

## 7. Device testing (cannot be validated in the simulator)

- [ ] **Geofencing & notifications on a real device:** grant Always location +
  notifications, save a card with a location, physically arrive (or use Xcode’s
  GPX location simulation) and confirm the entry notification fires, including
  after the app is backgrounded/relaunched.
- [x] Camera permission source copy explains that a photo may be saved with
  the card, in all 101 native variants. The 50 App Store locales also include photo and both location prompts. Run
  `python3 scripts/check-camera-permission-copy.py` to validate packaging.
  A captured/imported image is retained with a successfully saved scanned card
  when available; manual entry does not require the camera. There is no separate
  original-photo preference to turn off. Signed permission prompts and actual
  persistence still need device verification.
- [ ] **Camera scanning** of real barcodes (QR, Code128, PDF417, Aztec, EAN/UPC).
- [ ] **Original-image persistence:** scan a card, tap Save immediately, reopen
  — the original image must be present.
- [ ] Run a **TestFlight** beta before public release.

## 8. Watch app and Share extension

- [ ] The checked-in project now embeds the Watch app and iOS Share extension.
  Verify both product builds and exact signed host/extension App Group
  permissions; test real dummy barcode display on the watch.
- [ ] Verify Photos Share handoff, interrupted import, and all signed app
  products. See [offline and Share details](OFFLINE-COMPANION-AND-SHARE.md).

## 9. Known follow-ups (code, not strictly blocking)

- [ ] Rerun the historically failing native `OCRExtractionTests` on the candidate.
  The host text fixtures in `scripts/check-card-ocr.sh` cover local parsing and
  exclusion of member numbers from addresses. They do not run the Vision camera,
  on-device refinement or XCTest. Verify that only user-initiated map searches
  and pin actions request map results. Scans must not trigger address geocoding.
- [ ] `LocationService.swift` is dormant/unused (kept because it defines
  `RegionRefreshRequest` used by `APIClient.refreshRegions`). Consider removing
  it and the unused region-refresh endpoint, or wiring it up intentionally.
- [x] Structured URL construction replaced endpoint-string concatenation;
  regression cases cover reserved characters, nested URL values, base URL
  validation and dynamic path segments. Signed-device end-to-end tests remain.
- [ ] Dead `SignInButton` view remains in `OnboardingView.swift` after Clerk
  removal — safe to delete.
