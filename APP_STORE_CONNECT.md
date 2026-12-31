# CardOnCue — App Store Connect Submission Guide

Historical App Store listing copy and release checklist. For current native
platform, signing, App Group, and sync boundaries, read
[Offline Companion and Share](docs/OFFLINE-COMPANION-AND-SHARE.md). Use one
CardOnCue record with iOS, macOS, and visionOS versions.

---

## 0. Read this first — known gaps

| Item | Status | Action |
|---|---|---|
| Distribution signing and Share App Group | **Not verified** | Confirm the existing Apple team and release provisioning include the shared inbox App Group on the iOS host and Share extension. |
| Custom backend sync / Sign in with Apple | **Not functional** | The replacement API route is reachable, but no authenticated end-to-end account sync is verified. **Do not mention accounts, login, or cloud/server sync in the description.** |
| iCloud / CloudKit sync | **Not enabled** | The existing device-only barcode key cannot decrypt a different device’s mirrored records. Keep the library local until cross-device key recovery and migration are verified. |
| Apple Watch app | Ships embedded | Bundle ID `com.nathanfennel.CardOnCue.watchkitapp`. Watch apps do **not** get a separate App Store listing; screenshots are optional but recommended. |

---

## 1. App information

| Field | Value |
|---|---|
| **App name** | CardOnCue |
| **Subtitle** (30 char max) | `Your cards, right on cue` (24) |
| **Bundle ID** | `com.nathanfennel.CardOnCue` |
| **Watch bundle ID** | `com.nathanfennel.CardOnCue.watchkitapp` |
| **SKU** | `CARDONCUE001` (any unique string) |
| **Primary category** | Utilities |
| **Secondary category** | Finance *(or Shopping — see note)* |
| **Version** | 1.0 |
| **Build** | 1 |
| **Minimum iOS** | 17.0 |
| **Minimum watchOS** | 10.0 |
| **Devices** | iPhone + iPad (`TARGETED_DEVICE_FAMILY = 1,2`) + Apple Watch |
| **Content rights** | Verify rights for catalog artwork, merchant information and map data before answering |

> **Category note:** the app stores loyalty/membership cards and gift-card balances. *Utilities* is the safest primary. Avoid *Finance* as primary — it invites extra financial-services scrutiny during review.

---

## 2. Localizations

The app ships **85 localizations** (`CardOnCue/*.lproj`). You do **not** need App Store metadata for all 85 — App Store Connect only shows languages you explicitly add.

- **Minimum:** English (U.S.) — the development language.
- **Recommended:** add metadata for your top markets only (e.g. en-GB, es-MX, es-ES, fr-FR, de-DE, it, pt-BR, ja, ko, zh-Hans, zh-Hant). Every added locale needs its own description, keywords, **and screenshots**.
- Localizations without App Store metadata still work in-app; they just show the English store listing.

---

## 3. Store listing copy

### Promotional text (170 max, editable without a new build)
```
Save your membership cards, show a barcode offline, and choose the places where you’d like a reminder.
```

### Description
```
CardOnCue is a location-aware wallet for the cards that aren't in Apple Wallet —
warehouse club memberships, library cards, gym passes, loyalty programs and
one-time passes.

WALKS YOU THROUGH CHECKOUT
Choose a place for a reminder. When you arrive, tap the alert to open your saved card.

BUILT FOR REAL SCANNERS
Show a high-contrast barcode at checkout, even when you’re offline.

ADD CARDS IN SECONDS
Scan a barcode with the camera, import an existing photo from your library, or
type a number in by hand. Smart text recognition fills in the card name and
details for you.

PRIVATE BY DESIGN
Your iPhone encrypts saved barcode values and checks for nearby reminders on the device. You choose which places to save and whether to receive alerts.

ON YOUR WRIST
Use your paired Apple Watch to show supported barcodes from your iPhone.

ALSO INCLUDED
• Organize cards with categories, icons and custom artwork
• One-time passes with expiry dates
• Gift-card balance tracking with receipt photos
• Archive cards you no longer use
• Full dark mode support
• Open saved cards offline
```

### Keywords (100 char max, comma-separated, no spaces)
```
loyalty,membership,barcode,card,wallet,scanner,gym,library,costco,rewards,gift,QR,pass,store
```
(92 characters.)

### URLs
| Field | URL |
|---|---|
| Support URL *(required)* | `https://cardoncue.nathanfennel.com/support` |
| Marketing URL *(optional)* | `https://cardoncue.nathanfennel.com` |
| Privacy Policy URL *(required)* | `https://cardoncue.nathanfennel.com/privacy` |
| Terms URL | `https://cardoncue.nathanfennel.com/terms` |

All four pages (`/support`, `/privacy`, `/terms`, `/features`) exist and are public.

### What's New in This Version (1.0)
```
The first release of CardOnCue.
```

---

## 4. App Privacy ("nutrition label")

Treat this as a source review, not a completed declaration. Confirm the exact signed build, service retention, recipients and linkage against [Apple’s privacy definitions](https://developer.apple.com/app-store/app-privacy-details/) before entering answers.

| Flow | Evidence and checks |
|---|---|
| Private places and reminders | Region matching and distance sorting run on the phone. The directory gets a network identifier and result limit. The local OCR parser does not request map matches. User-initiated map searches and reverse geocoding use Apple services. Inspect those requests separately. Private pins never trigger a CardOnCue card or location report. |
| Scan feedback | Only Send submits the outcome, format, per-response UUID and any typed note. The endpoint retains feedback. Assess product interaction, user content, retention and server logs. The local hide flag uses the card ID. That ID and the installation ID are absent from the request. |
| Camera, Photos and Share | A scan or photo import may save an original and an enhanced image. Share stages a protected local image until save or discard. Review backup behavior, paired Watch transfer and the signed app group. |
| Network services | Check catalog and artwork downloads, provider logs, redirects and external links. There is no active view call to the legacy cloud card creation, template matching or brand discovery methods. Recheck before release. Debug iCloud preview is separate. |

Run `bash scripts/check-card-privacy.sh` to intercept synthetic requests locally. The test does not establish live server behavior or change a declaration.

---

## 5. Age rating

Use [Apple’s capability definitions](https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions/) and answer for the submitted build. Do not preselect an age result.

* Shared Location appears absent in this revision. Private reminders, local pin editing and directory lookup have no person or group recipient. Reassess if a community reporting feature returns.
* Scan feedback goes to the service privately. Confirm the reviewed directory does not broadly distribute user submissions. No social feed or person-to-person messaging was found.
* Verify links open externally and the release has no unrestricted in-app browser. Check the remaining content questions and regional results against the actual catalog.

## 6. Export compliance

`CardOnCue/Info.plist` declares `ITSAppUsesNonExemptEncryption = false`. Confirm the signed products and actual encryption flows against [Apple’s export guidance](https://developer.apple.com/documentation/security/complying_with_encryption_export_regulations) before answering. The local source declaration alone does not determine the result.

---

## 7. App Review notes

Paste into **App Review Information → Notes**:

```
CardOnCue stores barcodes locally. A user can tap a nearby reminder to open a saved card.

No account is required for local card storage. Reminders require permission.
Store lookup uses the network. Scan feedback is sent only when the user taps Send.

WHY THE APP REQUESTS "ALWAYS" LOCATION:
The core feature is a geofence reminder. The app registers CoreLocation region
monitoring for stores the user has saved to a card, and posts a LOCAL notification
when the user arrives so the card is ready to scan at checkout. This requires
Always authorization to work while the app is backgrounded. Reminder matching runs on the device. Map search and reverse geocoding use Apple services.

WHY THE APP REQUESTS CAMERA:
To scan a physical membership card. A photo may be saved with the card.

WHY THE APP REQUESTS PHOTO LIBRARY:
So the user can import an existing photo of a card instead of scanning it.

TESTING WITHOUT A PHYSICAL CARD:
Reviewers can add a card without scanning: on the card list tap "+" and choose
manual entry, then type any number (e.g. 123456789012) and pick a barcode type.
The generated barcode renders immediately. A location can be attached from the
card detail screen to exercise the geofence feature.

APPLE WATCH:
The paired Watch receives active cards over WatchConnectivity. Use a synthetic QR card to test presentation on the wrist.
```

---

## 8. Screenshots

### Required sizes (App Store Connect, current requirements)

You only need to upload the **largest** size per device family; App Store Connect
scales down for smaller devices.

| Device family | Required? | Simulator to use | Portrait px |
|---|---|---|---|
| iPhone 6.9" | **Required** | iPhone 17 Pro Max | 1320 × 2868 |
| iPad 13" | **Required** (app supports iPad) | iPad Pro 13-inch (M5) | 2064 × 2752 |
| Apple Watch | Optional | Apple Watch Ultra / Series 10 | 410 × 502 (Ultra: 502 × 610) |

- 3–10 screenshots per size. First 2–3 are what users actually see — lead with the value proposition.
- No device frames or transparency. No "alpha" channel.

### Suggested screenshot sequence
1. **Arrive & get notified** — the geofence notification with the card ready
2. **Card list** — several cards with icons/artwork
3. **Barcode detail** — a large, crisp, scannable barcode
4. **Scan a card** — the scanner with the confidence meter
5. **Apple Watch** — barcode on the wrist
6. **Privacy** — choosing private reminder locations

### Capturing them
```bash
# boot + install + launch
xcrun simctl boot "iPhone 17 Pro Max"
xcrun simctl install booted /path/to/CardOnCue.app
xcrun simctl launch booted com.nathanfennel.CardOnCue

# capture at native resolution
xcrun simctl io booted screenshot ~/Desktop/shots/iphone-6.9-01.png
```
For a synthetic library, launch a disposable Debug installation with `--seed-demo-data`. It uses a fresh in-memory library. Check the final localized copy and rendered screenshots separately on the selected release build.

> **Note:** screenshots are intentionally **not** committed to this repo.

---

## 9. Build, archive, upload

```bash
# 1. Set your Team ID first (project.yml → DEVELOPMENT_TEAM, all 4 targets)

# 2. Archive (Release)
xcodebuild -project CardOnCue.xcodeproj \
  -scheme CardOnCue \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath build/CardOnCue.xcarchive \
  archive

# 3. Export + upload
xcodebuild -exportArchive \
  -archivePath build/CardOnCue.xcarchive \
  -exportOptionsPlist ExportOptions.plist \
  -exportPath build/export
```
Or simply **Xcode → Product → Archive → Distribute App**, which is less error-prone
for a first submission.

Requires the **watchOS platform installed** (`xcodebuild -downloadPlatform watchOS`)
because the scheme embeds the Watch app.

---

## 10. Pre-submission checklist

- [ ] `DEVELOPMENT_TEAM` set on all four targets
- [ ] Signed continuity and migration checks passed before any production iCloud change
- [ ] App ID does **not** need Push Notifications (the app uses local notifications only — the unused `remote-notification` background mode and `aps-environment` entitlement were removed)
- [ ] Version 1.0 / Build 1 (bump the build for every upload)
- [ ] Screenshots uploaded for iPhone 6.9" and iPad 13"
- [ ] Privacy Policy URL reachable
- [ ] App Privacy answers completed (see §4, including feedback and service review)
- [ ] Age questions reviewed against the signed build and regional results recorded
- [ ] App Review notes pasted (see §7)
- [ ] Description contains **no** claim of account/cloud sync (not functional — see §0)
- [ ] Tested a fresh install: onboarding → add card manually → barcode renders

---

## 11. Build health (as of 2026-07-21)

Full clean build of the scheme (iPhone app **and** embedded Watch app), Debug,
iOS Simulator:

```
** BUILD SUCCEEDED **   0 errors   1 warning
```

The single remaining warning is
`BarcodeScannerView.swift:1335` — capture of non-Sendable `BarcodeScannerViewModel`
in a `@Sendable` closure. It is a Swift 6 readiness note, not a defect, and does
not affect submission. Fixing it properly requires isolating the AVCaptureSession
work behind an actor; marking the view model `@MainActor` was tried and cascades
into 19 new warnings because the capture session runs on its own queue.

Two `appintentsmetadataprocessor: Metadata extraction skipped` lines are emitted by
the toolchain because the app links no AppIntents framework. They are informational
and cannot be silenced without adding App Intents.
