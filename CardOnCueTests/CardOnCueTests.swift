//
//  CardOnCueTests.swift
//  CardOnCueTests
//
//  Created by Nathan Fennel on 11/22/25.
//

import CoreLocation
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import CardOnCue

struct CardOnCueTests {

    @Test @MainActor func appBundleHasNoIssuerArtworkOrOfflineIconCatalog() {
        #expect(Bundle.main.url(forResource: "BrandLogos", withExtension: nil) == nil)
        #expect(Bundle.main.url(forResource: "brand_registry_snapshot", withExtension: "json") == nil)
        #expect(Bundle.main.url(forResource: "reviewed-issuer-artwork", withExtension: "json") == nil)
        #expect(Bundle.main.url(forResource: "artwork", withExtension: "json") == nil)
        let card = CardModel(userId: "test", name: "AH Bonuskaart", barcodeType: .qr, payloadEncrypted: Data())
        #expect(card.cueBrandStyle?.asset?.url.isFileURL != true)
    }

    @Test func apiURLPreservesMerchantNamesAndWebsiteValues() throws {
        let base = try #require(CardOnCueAPIURL.validatedBase("https://cardoncue.nathanfennel.com/api/"))
        let name = "AT&T + Café #1"
        let website = "https://example.com/a?offer=1&next=C++#terms"
        let url = try #require(CardOnCueAPIURL.make(base: base, path: ["v1", "brands", "resolve"], query: [
            URLQueryItem(name: "name", value: name),
            URLQueryItem(name: "locationName", value: "A&B"),
            URLQueryItem(name: "website", value: website)
        ]))
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(parts.path == "/api/v1/brands/resolve")
        #expect(parts.fragment == nil)
        #expect(parts.queryItems == [
            URLQueryItem(name: "name", value: name),
            URLQueryItem(name: "locationName", value: "A&B"),
            URLQueryItem(name: "website", value: website)
        ])
        #expect(url.absoluteString.contains("AT%26T%20%2B%20Caf%C3%A9%20%231"))
        #expect(url.absoluteString.contains("C%2B%2B%23terms"))
        #expect(!url.absoluteString.contains("+"))
    }

    @Test func apiURLRejectsUnsafeBaseAndRouteTraversal() throws {
        for raw in ["relative/api", "http://example.com/api", "https://user:pass@example.com/api",
                    "https://example.com/api?other=1", "https://example.com/api#extra",
                    "https://example.com/a/../api"] {
            #expect(CardOnCueAPIURL.validatedBase(raw) == nil)
        }
        #expect(CardOnCueAPIURL.validatedBase("http://localhost:3000/api") == nil)
        #expect(CardOnCueAPIURL.validatedBase("http://localhost:3000/api", allowLocalHTTP: true) != nil)
        #expect(CardOnCueAPIURL.validatedBase("http://example.com/api", allowLocalHTTP: true) == nil)
        let base = try #require(CardOnCueAPIURL.validatedBase("https://example.com/api"))
        for unsafe in ["", ".", "..", "abc/def", "abc\\def"] {
            #expect(CardOnCueAPIURL.make(base: base, path: ["v1", "cards", unsafe, "locations"]) == nil)
        }
        let url = try #require(CardOnCueAPIURL.make(base: base, path: ["v1", "networks", "local?branch#A", "locations"], query: [
            URLQueryItem(name: "limit", value: "50"),
            URLQueryItem(name: "near", value: "52.01,4.35")
        ]))
        #expect(url.absoluteString == "https://example.com/api/v1/networks/local%3Fbranch%23A/locations?limit=50&near=52.01%2C4.35")
    }

    // Issuer artwork must not be bundled; approved remote catalog assets may resolve later.
    @Test @MainActor func savedCardsDoNotResolveBundledIssuerLogos() {
        let card = CardModel(userId: "test", name: "Sam’s AH Bonuskaart", barcodeType: .qr, payloadEncrypted: Data())
        card.setIcon(.sfSymbol("cart.fill"))
        #expect(card.cueBrandStyle?.asset?.url.isFileURL != true)
        card.name = "My grocery card"
        card.metadata["websiteUrl"] = "https://www.ah.nl/bonus"
        #expect(card.cueBrandStyle?.asset?.url.isFileURL != true)
        for merchant in ["Albert Heijn (Bonuskaart)", "Lidl Plus", "Chuck E. Cheese Fun Pass"] {
            #expect(CardCueBrandCatalog.shared.style(merchant)?.asset?.url.isFileURL != true)
        }
    }

    @Test @MainActor func libraryArtworkChoicesResolveAndPersistByStableID() async throws {
        let png = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNgYPj/HwADAgH/5ncLrgAAAABJRU5ErkJggg=="))
        let first = String(repeating: "a", count: 64)
        let second = CardCueCatalogWire.digest(png)
        func option(_ id: String, _ label: String, _ sha: String) -> [String: Any] {
            [
                "id": id, "label": label,
                "image": ["path": "images/\(sha).png", "sha256": sha, "kind": "official-issuer-logo",
                          "checkedOn": "2026-12-06", "expiresOn": "2099-03-06"],
            ]
        }
        let bytes = try JSONSerialization.data(withJSONObject: [
            "schemaVersion": 1, "market": "US", "state": "CO",
            "systems": [[
                "id": "CO0034", "names": ["Denver Public Library"], "hosts": ["denverlibrary.org"],
                "options": [option("full-logo", "Full logo", first), option("site-icon", "Website icon", second)],
            ]],
            "additionalIssuers": [[
                "id": "co-school-080480000749", "names": ["Lawrence Elementary School Library"],
                "hosts": ["lawrence.jeffcopublicschools.org"],
                "options": [option("full-logo", "Full logo", second)],
            ]],
        ])
        let revision = CardCueCatalogWire.digest(bytes)
        let origin = CardCueCatalogWire.artworkOrigin
        let manifest = CardCueCatalogWire.USManifest(
            schemaVersion: 1, market: "US", revision: revision, sourceDate: "2026-12-06",
            baseUrl: origin.absoluteString + CardCueCatalogWire.libraryArtworkPath + "releases/\(revision)/",
            index: .init(path: "artwork.json", sha256: revision, bytes: bytes.count)
        )

        let index = try #require(CardCueCatalogWire.readLibraryArtwork(manifest, bytes: bytes))
        let choices = index.options(labels: ["Denver Public Library Card"], website: nil)
        #expect(choices.map(\.id) == ["CO0034/full-logo", "CO0034/site-icon"])
        #expect(index.options(labels: [], website: "https://www.denverlibrary.org/locations").count == 2)
        #expect(index.options(labels: ["Colorado Public Library"], website: "https://denverlibrary.org.example.com").isEmpty)
        #expect(index.asset("CO0034/missing") == nil)
        let school = index.options(labels: ["Lawrence Elementary School Library"], website: nil)
        #expect(school.map(\.id) == ["co-school-080480000749/full-logo"])
        #expect(index.asset("co-school-080480000749/full-logo")?.url == school.first?.asset.url)
        #expect(index.options(labels: ["Denver Public Library"], website: "https://lawrence.jeffcopublicschools.org").isEmpty)
        var tampered = bytes
        tampered[0] ^= 1
        #expect(CardCueCatalogWire.readLibraryArtwork(manifest, bytes: tampered) == nil)

        let choice = try #require(choices.last)
        let card = CardModel(userId: "test", name: "Denver Public Library", barcodeType: .qr, payloadEncrypted: Data())
        card.setIcon(.libraryArtwork(choice.id))
        let saved = try #require(card.getIcon())
        #expect(saved.type == .libraryArtwork)
        #expect(index.asset(saved.value)?.url == choice.asset.url)
        #expect(choice.asset.url.absoluteString.hasPrefix(origin.absoluteString + CardCueCatalogWire.libraryArtworkPath))

        let cache = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: cache) }
        let manifestBytes = try JSONEncoder().encode(manifest)
        let catalog = CardCueBrandCatalog(cacheDirectory: cache) { path, _ in
            if path.hasSuffix("/manifest.json") { return manifestBytes }
            if path.hasSuffix("/artwork.json") { return bytes }
            throw URLError(.badURL)
        }
        await catalog.refreshLibraryArtworkIfDue()
        let downloadedAsset = try #require(catalog.libraryArtworkAsset(saved.value))
        let artworkDirectory = cache.appendingPathComponent("artwork", isDirectory: true)
        let assets = CardCueCatalogAssets(directory: artworkDirectory) { _ in png }
        #expect(await assets.image(for: downloadedAsset)?.width == 1)

        let offlineCatalog = CardCueBrandCatalog(cacheDirectory: cache) { _, _ in
            throw URLError(.notConnectedToInternet)
        }
        let offlineAssets = CardCueCatalogAssets(directory: artworkDirectory) { _ in
            Issue.record("Unexpected artwork download while using the disk cache")
            throw URLError(.notConnectedToInternet)
        }
        await offlineCatalog.refreshLibraryArtworkIfDue()
        #expect(offlineCatalog.libraryArtworkChoices(for: card).map(\.id) == choices.map(\.id))
        let restoredAsset = try #require(offlineCatalog.libraryArtworkAsset(saved.value))
        #expect(await offlineAssets.image(for: restoredAsset)?.width == 1)
        let reused = CardCueCatalogWire.Asset(
            url: origin.appendingPathComponent("another-release/images/\(second).png"), expiresAt: restoredAsset.expiresAt
        )
        let newReleaseAssets = CardCueCatalogAssets(directory: artworkDirectory) { _ in
            Issue.record("Unexpected download for an identical image in a new release")
            throw URLError(.notConnectedToInternet)
        }
        #expect(await newReleaseAssets.image(for: reused)?.width == 1)
        let expired = CardCueCatalogWire.Asset(url: restoredAsset.url, expiresAt: .distantPast)
        #expect(await offlineAssets.image(for: expired) == nil)

        let cachedImage = artworkDirectory.appendingPathComponent(second)
        try Data([0]).write(to: cachedImage, options: .atomic)
        let rejected = CardCueCatalogAssets(directory: artworkDirectory) { _ in Data([0]) }
        #expect(await rejected.image(for: restoredAsset) == nil)
        let repaired = CardCueCatalogAssets(directory: artworkDirectory) { _ in png }
        #expect(await repaired.image(for: restoredAsset)?.width == 1)
        #expect(try Data(contentsOf: cachedImage) == png)
    }

    @Test @MainActor func shrinkingArtworkCacheKeepsAnOfflineThumbnail() async throws {
        func artwork(_ color: UIColor) throws -> Data {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(size: CGSize(width: 160, height: 100), format: format).image { context in
                color.setFill()
                context.fill(CGRect(x: 10, y: 10, width: 140, height: 80))
            }
            // Pad the fixtures so a small test budget reliably evicts one original.
            return try #require(image.pngData()) + Data(count: 24 * 1024)
        }

        let firstBytes = try artwork(.blue)
        let secondBytes = try artwork(.green)
        func asset(_ bytes: Data) -> CardCueCatalogWire.Asset {
            let url = CardCueCatalogWire.artworkOrigin.appendingPathComponent("\(CardCueCatalogWire.digest(bytes)).png")
            return .init(url: url, expiresAt: .distantFuture)
        }
        let first = asset(firstBytes)
        let second = asset(secondBytes)
        let directory = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let initial = CardCueCatalogAssets(directory: directory) { url in
            url == first.url ? firstBytes : secondBytes
        }
        #expect(await initial.image(for: first)?.width == 160)
        #expect(await initial.image(for: second)?.width == 160)
        let oldest = directory.appendingPathComponent(first.digest)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000)], ofItemAtPath: oldest.path)

        let offline = CardCueCatalogAssets(directory: directory, diskBudget: 40 * 1024) { _ in
            throw URLError(.notConnectedToInternet)
        }
        let cached = await offline.cachedArtwork(for: first)
        let preview = try #require(cached)
        #expect(preview.isThumbnail)
        #expect(preview.image.width == 64)
        #expect(!FileManager.default.fileExists(atPath: oldest.path))
        #expect(await offline.image(for: first) == nil)
        #expect(await offline.cachedArtwork(for: second)?.isThumbnail == false)
        let expired = CardCueCatalogWire.Asset(url: first.url, expiresAt: .distantPast)
        #expect(await offline.cachedArtwork(for: expired) == nil)

        let online = CardCueCatalogAssets(directory: directory, diskBudget: 40 * 1024) { _ in firstBytes }
        #expect(await online.image(for: first)?.width == 160)
        let restored = CardCueCatalogAssets(directory: directory, diskBudget: 40 * 1024) { _ in
            throw URLError(.notConnectedToInternet)
        }
        #expect(await restored.cachedArtwork(for: first)?.isThumbnail == false)
        #expect(await restored.cachedArtwork(for: second)?.isThumbnail == true)
    }

    @Test @MainActor func customIconLoadsAfterTheAppContainerMoves() throws {
        let storage = CardImageStorageService.shared
        let cardID = UUID().uuidString
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 12, height: 12), format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 12, height: 12))
        }
        let saved = try storage.saveIconImage(image, cardId: cardID)
        defer { try? storage.deleteIconImage(for: cardID) }
        let previousURL = URL(fileURLWithPath: "/previous-container/Documents/CardImages")
            .appendingPathComponent(saved.lastPathComponent)

        #expect(storage.loadIconImage(previousURL.path)?.size == image.size)
        #expect(storage.loadIconImage(previousURL.absoluteString)?.size == image.size)
        #expect(storage.loadIconImage(saved.lastPathComponent)?.size == image.size)
        #expect(storage.loadIconImage("https://example.com/\(saved.lastPathComponent)") == nil)
    }

    @Test func placePhotosRequireAnExactPlaceAndAnApprovedThumbnailURL() throws {
        let validURL = "https://stockmedia.nathanfennel.com/media/example-branch-thumb.jpg"
        let feed = Data("""
        {
          "schemaVersion": 1,
          "photos": [
            {
              "placeKeys": ["albert-heijn:1246", "cardoncue:network-location-1"],
              "thumbnail": {"url": "\(validURL)"}
            },
            {
              "placeKeys": ["albert-heijn:1247"],
              "thumbnail": {"url": "https://example.com/media/example-branch-thumb.jpg"}
            },
            {
              "thumbnail": {"url": "\(validURL)"}
            }
          ]
        }
        """.utf8)

        let index = try #require(PlacePhotoCatalog.decode(feed))
        #expect(index[PlacePhotoCatalog.albertHeijnKey("1246")]?.absoluteString == validURL)
        #expect(index[PlacePhotoCatalog.networkKey("network-location-1")]?.absoluteString == validURL)
        #expect(index[PlacePhotoCatalog.albertHeijnKey("1247")] == nil)
        #expect(index[PlacePhotoCatalog.networkKey("1246")] == nil)
    }

    @Test @MainActor func issuerThemesAreLegibleInLightAndDarkLibrary() {
        for accent in [Color(red: 0, green: 0.61, blue: 0.82), .yellow, .red] {
            for dark in [false, true] {
                let palette = CardLibraryPalette(accent.resolve(in: EnvironmentValues()), dark: dark)
                func light(_ color: Color.Resolved) -> Float {
                    0.2126 * color.linearRed + 0.7152 * color.linearGreen + 0.0722 * color.linearBlue
                }
                func contrast(_ first: Float, _ second: Float) -> Float {
                    (max(first, second) + 0.05) / (min(first, second) + 0.05)
                }
                let ink: Float = palette.usesLightInk ? 1 : 0
                for background in [palette.highlight, palette.surface, palette.footer] {
                    #expect(contrast(light(background), ink) >= 4.5)
                }
                #expect(contrast(light(palette.footer), light(palette.accentInk)) >= 3)
            }
        }
    }

    @Test @MainActor func albertHeijnIsMonitoredWithoutAConfirmedPin() {
        let store = CLLocation(latitude: 52.0712071, longitude: 4.4944326)
        let targets = GeofenceManager.nearbyTargets(pins: [], bonusCardID: "bonus", around: store)
        let target = targets.values.first { $0.locationId == "node-34044455" }
        #expect(target?.cardId == "bonus")
        #expect(targets.count <= 20)
        #expect(GeofenceManager.nearbyTargets(pins: [], bonusCardID: nil, around: store).isEmpty)
    }

    @Test @MainActor func confirmedPinTakesPrecedenceOverMappedStore() {
        let store = CLLocation(latitude: 52.0712071, longitude: 4.4944326)
        let pin = CardGeofenceTarget(cardId: "bonus", locationId: "confirmedReminder",
                                     latitude: store.coordinate.latitude, longitude: store.coordinate.longitude,
                                     radius: 100, name: "Private pin")
        let targets = GeofenceManager.nearbyTargets(pins: [pin], bonusCardID: "bonus", around: store).values
        #expect(targets.contains { $0.locationId == pin.locationId })
        #expect(!targets.contains { $0.locationId == "node-34044455" })
    }

    @Test @MainActor func automaticBarcodeBrightnessRequiresAFreshNearbyFix() {
        let now = Date()
        let coordinate = CLLocationCoordinate2D(latitude: 52.0712071, longitude: 4.4944326)
        let pin = CardGeofenceTarget(cardId: "card", locationId: "store", latitude: coordinate.latitude,
                                     longitude: coordinate.longitude, radius: 100, name: "Saved store")
        func location(at point: CLLocationCoordinate2D = coordinate, accuracy: Double = 10, age: TimeInterval = 0) -> CLLocation {
            CLLocation(coordinate: point, altitude: 0, horizontalAccuracy: accuracy,
                       verticalAccuracy: -1, timestamp: now.addingTimeInterval(-age))
        }

        #expect(GeofenceManager.isAtCardLocation(location(), targets: [pin], includesAlbertHeijn: false, now: now))
        #expect(GeofenceManager.isAtCardLocation(location(), targets: [], includesAlbertHeijn: true, now: now))
        #expect(!GeofenceManager.isAtCardLocation(location(), targets: [], includesAlbertHeijn: false, now: now))
        #expect(!GeofenceManager.isAtCardLocation(location(accuracy: 120), targets: [pin], includesAlbertHeijn: true, now: now))
        #expect(!GeofenceManager.isAtCardLocation(location(age: 30), targets: [pin], includesAlbertHeijn: true, now: now))
        let away = CLLocationCoordinate2D(latitude: coordinate.latitude + 0.01, longitude: coordinate.longitude)
        #expect(!GeofenceManager.isAtCardLocation(location(at: away), targets: [pin], includesAlbertHeijn: false, now: now))
    }

    @Test func recognisesBonuskaartFromSavedCardIdentity() {
        let bonus = CardModel(userId: "test", name: "AH Bonuskaart", barcodeType: .qr, payloadEncrypted: Data())
        let other = CardModel(userId: "test", name: "Other card", barcodeType: .qr, payloadEncrypted: Data())
        other.locationName = "Albert Heijn"
        #expect(AlbertHeijnDirectory.matchesCard(bonus))
        #expect(!AlbertHeijnDirectory.matchesCard(other))
        other.networkIds = [AlbertHeijnDirectory.networkID]
        #expect(AlbertHeijnDirectory.matchesCard(other))
    }

    @Test func visitKeepsItsDeliveryAndExpiryAfterRelaunch() throws {
        let arrival = Date(timeIntervalSince1970: 1_000)
        let visit = NearbyReminderVisit(cardID: "bonus", arrival: arrival, delay: 30, duration: 120)
        let restored = try JSONDecoder().decode(NearbyReminderVisit.self, from: JSONEncoder().encode(visit))
        #expect(restored.notificationID == visit.notificationID)
        #expect(restored.deliveryAt == arrival.addingTimeInterval(30))
        #expect(restored.expiresAt == arrival.addingTimeInterval(150))
        let next = NearbyReminderVisit(cardID: "bonus", arrival: arrival, delay: 0, duration: 120)
        #expect(next.notificationID != visit.notificationID)
        #expect(next.deliveryAt == arrival)
    }
}
