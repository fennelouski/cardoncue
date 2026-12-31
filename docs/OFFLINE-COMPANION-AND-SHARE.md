# Offline CardOnCue on iPhone, Mac, and Vision

## App and storage

Keep the existing `com.nathanfennel.CardOnCue` record, add macOS and visionOS
platform versions to that record when authorized, and use the same bundle ID
on the three production app targets. The iOS app remains the card presentation
surface. The Mac and Vision companion views are native management surfaces:
add, edit, search, archive, restore, and copy one saved field at a time. Editing
does not change an existing card's identity, opaque ciphertext, images, or
unrelated metadata. New cards have encrypted codes in the existing format.

There is no new network prerequisite for card management. Existing iOS SwiftData
schema, default store location, and keychain service are unchanged. The master
key remains device-only and must never be overwritten during recovery; first
key creation uses keychain add, and a read error is not treated as absence.
Release uses a local SwiftData store on every platform. The [Debug previews](CARD-CLOUD-PREVIEW.md)
use separate stores and keys. The V2 replica tests exercise synthetic data only.
Signed key recovery and production migration still need verification.

## Watch snapshots

The phone sends a complete active-card snapshot over WatchConnectivity. A key
failure or invalid row postpones the update. An empty active library clears
the Watch. The Watch reads the [received application context](https://developer.apple.com/documentation/watchconnectivity/wcsession/receivedapplicationcontext)
and stores only a selected card ID in its own defaults. It removes the two
previous barcode caches. The transport still carries barcode values.
Verify actual transport, offline relaunch, large libraries, edit refresh and
notification taps on a paired device. An unknown or expired reminder cannot
restore a missing card. A tap before a usable snapshot may be ignored.

## Share sheet

In Photos or another supported app: share one image, select CardOnCue, and
confirm adding it. Open CardOnCue and tap **Review shared card**. Barcode and
OCR run on-device. Edit the merchant/code/format/member ID, type a code if none
was found, and save. **Later** retains the staged image; **Discard Image**
requires confirmation. An encrypted card and its import ID are committed
before cleanup; retry after interrupted cleanup does not duplicate the card.
The source image is not uploaded or automatically retained with the saved card.
The inbox is limited, strips original metadata and source filenames, and writes
images atomically under iOS file protection.

The App Group `group.com.nathanfennel.CardOnCue` must be available to the exact
host and share extension App IDs in developer provisioning. A simulator build
or matching entitlement files do not prove that a signed distribution build
will have that capability. No registration or provisioning change was made.

## Reminder and branch boundaries

A saved share card does not enable location. Nearby reminders are opt-in and
use confirmed private pins or nearby mapped Albert Heijn stores for a
recognized Bonuskaart. The app watches up to 20 regions and gives a confirmed
pin precedence over a nearby mapped store. With Always and Precise Location
access, Core Location can wake the app for arrivals, departures, and
significant movement. The app uses significant movement to choose nearby
stores from a bundled extract. Alert scheduling and location matching run
on the device.

Each arrival creates one generic local notification using the selected delay
and display duration. Leaving cancels a pending reminder and removes a
delivered one. iOS can defer expiration cleanup while the app is suspended.
The next location event or foreground refresh clears expired reminders.
Actual delivery at a store still needs signed-device verification.

The public `CardOnCue/Resources/albert-heijn-reminder-stores.json` resource
contains shop coordinates from [OpenStreetMap contributors](https://www.openstreetmap.org/copyright)
under the [Open Database License](https://opendatacommons.org/licenses/odbl/1-0/).
The extract selects supermarket and convenience shop nodes, ways and relations
in the bounding box `49.49,2.4,54,7.3` by Albert Heijn, Albert Heijn XL and
Albert Heijn to go brand or name tags, including the Wikidata brand IDs
`Q1653985`, `Q78163765`, and `Q77971185`. Way and relation coordinates are
their Overpass centers. Coverage depends on the map snapshot. The public
merchant directory remains separate from reminder coordinates and private
pins. MapKit search results and user activity do not populate either dataset.

**Suggest branch locations** is off until explicitly enabled. When foreground
and eligible, it makes at most one fresh location request in a short session.
A suggestion requires exactly one distinct card and 2–45 seconds of card
presentation, with a fix no worse than 35 metres. There is no claim that a
barcode was scanned. A suggestion only appears after returning to the library
and waiting at least 30 seconds. No automatic sheet interrupts card display.
A user can review/edit the pin and save it separately as a private
location, dismiss it for 24 hours, snooze it for four hours, or turn off
suggestions. The pending coordinate is held in memory, expires after 24 hours,
and does not survive a restart.

Shared contribution is intentionally separate and unavailable in this build.
The staged `UnverifiedContribution` data contract requires separate affirmative
consent and carries exactly merchant and user-confirmed coordinates. A future
authorized transport must reject extra keys and unknown merchant identities, apply
abuse controls with minimally retained audit metadata, and keep submissions
nonpublic. No contributor history or precise arrival coordinates should be
collected beyond the chosen branch pin. Deduplicate against independent,
authorized data/aliases; require independently confirmed corroboration or manual
review before promotion. Do not use Apple map data as a durable directory seed.
No live API, upload or publication was added by this work. Before enabling
contribution, review the App Privacy disclosure against the exact data and
retention in the authorized implementation.

## Live link and release checks

The native default now points directly to `https://cardoncue.nathanfennel.com/api`.
On November 25, 2026, read-only GETs to support, privacy and terms returned
HTTP 200, and the Vercel hostname redirected to the replacement. The brands
snapshot route returned JSON HTTP 401 without credentials, showing the route
is reachable, not that authenticated server behavior works.

Build and offline fixture checks are not an App Store release. Remaining
review gates include native App Store icons/screenshots, release signing /
shared App Group verification, actual App Store record platform configuration,
UI verification of manual edits/Copy on all targets, and a real Photos
share handoff and denied/allowed reminder test on iOS. No App Store action,
backend deployment, or production card-library modification was performed.
