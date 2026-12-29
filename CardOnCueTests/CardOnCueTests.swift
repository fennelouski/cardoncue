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
@testable import CardOnCue

struct CardOnCueTests {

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

    @Test @MainActor func savedCardsResolveBundledLogosOnDevice() throws {
        let card = CardModel(userId: "test", name: "Sam’s AH Bonuskaart", barcodeType: .qr, payloadEncrypted: Data())
        card.setIcon(.sfSymbol("cart.fill"))
        let albertHeijn = try #require(card.cueBrandStyle?.asset)
        #expect(albertHeijn.url.isFileURL)
        #expect(CardCueBrandCatalog.shared.style("Albert Heijn (Bonuskaart)")?.asset == albertHeijn)

        card.name = "My grocery card"
        card.metadata["websiteUrl"] = "https://www.ah.nl/bonus"
        #expect(card.cueBrandStyle?.asset == albertHeijn)
        #expect(CardCueBrandCatalog.shared.style("Lidl Plus")?.asset?.url.isFileURL == true)
        #expect(CardCueBrandCatalog.shared.style("Chuck E. Cheese Fun Pass")?.asset?.url.isFileURL == true)
        #expect(CardCueBrandCatalog.shared.style("Unlisted local merchant") == nil)
    }

    @Test func allBundledLogoFilesMatchTheCatalogAndDecode() throws {
        let index = try #require(CardCueCatalogWire.bundledLogos(in: .main))
        let assets = Set(index.global.values.compactMap(\.asset))
        let catalogURL = try #require(Bundle.main.url(forResource: "catalog", withExtension: "json", subdirectory: "BrandLogos"))
        let catalog = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: catalogURL)) as? [String: Any])
        let rows = try #require(catalog["logos"] as? [[String: Any]])
        #expect(assets.count >= 24)
        #expect(assets.count == rows.count)
        for asset in assets {
            let image = try #require(asset.decodeImage(Data(contentsOf: asset.url)))
            #expect(image.width > 0 && image.height > 0)
        }
    }

    @Test @MainActor func bundledIssuerThemesAreLegibleInLightAndDarkLibrary() throws {
        let index = try #require(CardCueCatalogWire.bundledLogos(in: .main))
        let styles = Dictionary(grouping: index.global.values, by: \.merchantID).values.compactMap(\.first)
        #expect(styles.count >= 25)
        #expect(CardCueBrandCatalog.shared.style("AH Bonuskaart")?.accentRGB == 0x009BD2)
        #expect(CardCueBrandCatalog.shared.style(website: "https://www.jumbo.com/")?.accentRGB == 0xF6CD2E)
        #expect(CardCueBrandCatalog.shared.style("Zara Gift Card")?.typeDesign == .serif)
        #expect(CardCueBrandCatalog.shared.style("Zara Cadeaukaart")?.asset?.url.isFileURL == true)

        for style in styles {
            #expect(style.accentRGB != nil)
            for dark in [false, true] {
                let palette = CardLibraryPalette(style.accent.resolve(in: EnvironmentValues()), dark: dark)
                func light(_ color: Color.Resolved) -> Float {
                    0.2126 * color.linearRed + 0.7152 * color.linearGreen + 0.0722 * color.linearBlue
                }
                func contrast(_ first: Float, _ second: Float) -> Float {
                    (max(first, second) + 0.05) / (min(first, second) + 0.05)
                }
                let ink: Float = palette.usesLightInk ? 1 : 0
                for background in [palette.highlight, palette.surface, palette.footer] {
                    #expect(contrast(light(background), ink) >= 4.5, "\(style.displayName)")
                }
                #expect(contrast(light(palette.footer), light(palette.accentInk)) >= 3, "\(style.displayName)")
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
