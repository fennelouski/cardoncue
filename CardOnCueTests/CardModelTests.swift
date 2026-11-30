//
//  CardModelTests.swift
//  CardOnCueTests
//
//  Unit tests for card encryption, grouping, and geofence flattening.
//

import Foundation
import Testing
import CryptoKit
import SwiftData
@testable import CardOnCue

struct CardModelTests {

    @Test func encryptionRoundTrip() throws {
        let key = SymmetricKey(size: .bits256)
        let payload = "1234-5678-ABCD"
        let card = try CardModel.createWithEncryptedPayload(
            userId: "test",
            name: "Test Card",
            barcodeType: .qr,
            payload: payload,
            masterKey: key
        )
        #expect(card.payloadEncrypted.isEmpty == false)
        let decrypted = try card.decryptPayload(masterKey: key)
        #expect(decrypted == payload)
    }

    @Test func groupKeyPrefersNetworkId() throws {
        let key = SymmetricKey(size: .bits256)
        let card = try CardModel.createWithEncryptedPayload(
            userId: "u", name: "Costco Membership", barcodeType: .qr,
            payload: "x", masterKey: key, metadata: ["networkId": "net_costco"]
        )
        #expect(card.groupKey == "net_costco")
    }

    @Test func sameBrandDifferentCardholdersShareGroupKey() throws {
        let key = SymmetricKey(size: .bits256)
        let nathan = try CardModel.createWithEncryptedPayload(
            userId: "u", name: "Costco Membership", barcodeType: .qr,
            payload: "x", masterKey: key, metadata: ["personName": "Nathan"]
        )
        let sarah = try CardModel.createWithEncryptedPayload(
            userId: "u", name: "Costco", barcodeType: .qr,
            payload: "y", masterKey: key, metadata: ["personName": "Sarah"]
        )
        #expect(nathan.groupKey == sarah.groupKey)
        #expect(nathan.cardholderName == "Nathan")
        #expect(sarah.cardholderName == "Sarah")
    }

    @Test func geofenceTargetsIncludePrimaryAndAdditional() throws {
        let container = try ModelContainer(
            for: CardModel.self, CardLocation.self, SavedLocation.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)

        let key = SymmetricKey(size: .bits256)
        let card = try CardModel.createWithEncryptedPayload(
            userId: "u", name: "Costco", barcodeType: .qr, payload: "x", masterKey: key
        )
        card.locationLatitude = 40.0150
        card.locationLongitude = -105.2705
        card.locationName = "Costco Boulder"
        context.insert(card)

        let denver = CardLocation(latitude: 39.7392, longitude: -104.9903, name: "Costco Denver")
        context.insert(denver)
        denver.card = card
        try context.save()

        let targets = card.geofenceTargets
        #expect(targets.count == 2)
        #expect(targets.contains { $0.locationId == "primary" })
        #expect(targets.contains { $0.locationId == denver.id })
        // Region identifiers are "<cardId>|<locationId>".
        #expect(targets.allSatisfy { $0.id.contains("|") })
    }

    @Test func geofenceEnabledDefaultsTrueAndToggles() throws {
        let key = SymmetricKey(size: .bits256)
        let card = try CardModel.createWithEncryptedPayload(
            userId: "u", name: "Card", barcodeType: .qr, payload: "x", masterKey: key
        )
        #expect(card.isGeofenceEnabled == true)
        card.isGeofenceEnabled = false
        #expect(card.isGeofenceEnabled == false)
    }

    @Test func softDeleteHidesCardAndRestoreReveals() throws {
        let key = SymmetricKey(size: .bits256)
        let card = try CardModel.createWithEncryptedPayload(
            userId: "u", name: "Test Card", barcodeType: .qr, payload: "x", masterKey: key
        )
        #expect(card.archivedAt == nil)

        card.archivedAt = Date()
        #expect(card.archivedAt != nil, "Card should be archived after soft delete")

        card.archivedAt = nil
        #expect(card.archivedAt == nil, "Card should be visible again after restore")
    }

    @Test func permanentDeleteRemovesFromContext() throws {
        let container = try ModelContainer(
            for: CardModel.self, CardLocation.self, SavedLocation.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        let key = SymmetricKey(size: .bits256)
        let card = try CardModel.createWithEncryptedPayload(
            userId: "u", name: "Delete Me", barcodeType: .qr, payload: "x", masterKey: key
        )
        context.insert(card)
        try context.save()

        context.delete(card)
        try context.save()

        let remaining = try context.fetch(FetchDescriptor<CardModel>())
        #expect(remaining.isEmpty, "Card should be gone after permanent delete")
    }
}

extension CardModelTests {
    @MainActor @Test func allSavedPlacesAreAvailableAfterReopening() throws {
        let schema = Schema([CardModel.self, CardLocation.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let writer = ModelContext(container)
        let card = try CardModel.createWithEncryptedPayload(
            userId: "u", name: "Library", barcodeType: .qr, payload: "x",
            masterKey: SymmetricKey(size: .bits256)
        )
        card.locationName = "Central"
        card.locationLatitude = 52.07
        card.locationLongitude = 4.5
        writer.insert(card)
        let central = CardLocation(latitude: 52.07, longitude: 4.5, name: "Central", address: "One Main St")
        let north = CardLocation(latitude: 52.08, longitude: 4.5, name: "North")
        let south = CardLocation(latitude: 52.06, longitude: 4.5, name: "South")
        [central, north, south].forEach { writer.insert($0) }
        card.locations = [central, north, south]
        card.addNamedPlace(" Bookmobile ")
        card.addNamedPlace("bookmobile")
        try writer.save()

        let reader = ModelContext(container)
        let persisted = try #require(try reader.fetch(FetchDescriptor<CardModel>()).first)
        #expect(persisted.savedPlaceRows.map(\.name) == ["Central", "North", "South", "Bookmobile"])
        #expect(persisted.savedPlaceRows.first?.address == "One Main St")
        #expect(!persisted.geofenceTargets.contains { $0.name == "Bookmobile" })
    }

    @Test func legacyPrimaryAndSameNameDifferentBranchesRemainVisible() throws {
        let card = try CardModel.createWithEncryptedPayload(
            userId: "u", name: "Library", barcodeType: .qr, payload: "x",
            masterKey: SymmetricKey(size: .bits256)
        )
        card.locationName = "Legacy branch"
        card.locations = [
            CardLocation(latitude: 52.07, longitude: 4.5, name: "Library", address: "One Main St"),
            CardLocation(latitude: 52.08, longitude: 4.5, name: "Library", address: "Two Main St")
        ]
        #expect(card.savedPlaceRows.map(\.name) == ["Legacy branch", "Library", "Library"])
        #expect(Set(card.savedPlaceRows.compactMap(\.address)) == ["One Main St", "Two Main St"])
    }
}
