import CryptoKit
import Foundation
import SwiftData

struct CardCloudLocation: Codable {
    var id: String
    var latitude: Double
    var longitude: Double
    var name: String
    var address: String?
    var radius: Double
    var networkId: String?

    init(_ location: CardLocation) {
        id = location.id
        latitude = location.latitude
        longitude = location.longitude
        name = location.name
        address = location.address
        radius = location.radius
        networkId = location.networkId
    }

    func apply(to location: CardLocation) {
        location.latitude = latitude
        location.longitude = longitude
        location.name = name
        location.address = address
        location.radius = radius
        location.networkId = networkId
    }

    func model() -> CardLocation {
        let location = CardLocation(id: id, latitude: latitude, longitude: longitude,
                                    name: name, address: address, radius: radius, networkId: networkId)
        return location
    }
}

struct CardCloudSnapshot: Codable {
    // Import retry tokens, legacy reporting IDs and reminder consent never
    // identify a card on a second device. Private branch coordinates do sync.
    private static let localFields: Set<String> = ["sharedImportID", "serverCardId", "geofenceEnabled"]

    var schema = 1
    var id: String
    var name: String
    var barcode: String
    var format: String
    var tags: [String]
    var networkIds: [String]
    var validFrom: Date?
    var validTo: Date?
    var oneTime: Bool
    var usedAt: Date?
    var metadata: [String: String]
    var createdAt: Date
    var archivedAt: Date?
    var locationLatitude: Double?
    var locationLongitude: Double?
    var locationRadius: Double
    var locationName: String?
    var locations: [CardCloudLocation]
    var iconName: String?
    var iconData: String?

    init(_ card: CardModel, key: SymmetricKey) throws {
        id = card.id
        name = card.name
        barcode = try card.decryptPayload(masterKey: key)
        format = card.barcodeTypeRaw
        tags = card.tags
        networkIds = card.networkIds
        validFrom = card.validFrom
        validTo = card.validTo
        oneTime = card.oneTime
        usedAt = card.usedAt
        metadata = card.metadata.filter { !Self.localFields.contains($0.key) }
        createdAt = card.createdAt
        archivedAt = card.archivedAt
        locationLatitude = card.locationLatitude
        locationLongitude = card.locationLongitude
        locationRadius = card.locationRadius
        locationName = card.locationName
        locations = (card.locations ?? []).map(CardCloudLocation.init).sorted { $0.id < $1.id }
        iconName = card.iconName
        // File-backed icons remain local until the attachment transport is implemented.
        let icon = card.getIcon()
        iconData = icon?.type == .image || icon?.type == .drawing ? nil : card.iconDataJSON
        try validate()
    }

    /// Reject malformed envelopes before encryption or any local model edits.
    /// The preview transports scalar icons only; accepting a received image or
    /// drawing path would let another device select an arbitrary local file.
    /// This does not enable migration, CloudKit, or release sync.
    private func validate() throws {
        func coordinate(_ latitude: Double, _ longitude: Double) -> Bool {
            latitude.isFinite && longitude.isFinite
                && (-90...90).contains(latitude) && (-180...180).contains(longitude)
        }
        let primaryValid: Bool
        switch (locationLatitude, locationLongitude) {
        case (nil, nil): primaryValid = true
        case let (.some(latitude), .some(longitude)): primaryValid = coordinate(latitude, longitude)
        default: primaryValid = false
        }
        guard schema == 1, UUID(uuidString: id) != nil,
              BarcodeType(rawValue: format) != nil,
              locationRadius.isFinite, locationRadius > 0, primaryValid,
              Set(locations.map(\.id)).count == locations.count,
              locations.allSatisfy({ !$0.id.isEmpty && coordinate($0.latitude, $0.longitude)
                  && $0.radius.isFinite && $0.radius > 0 }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        if metadata["reminderLatitude"] != nil || metadata["reminderLongitude"] != nil ||
            metadata["reminderLocationSource"] != nil {
            guard metadata["reminderLocationSource"] == "userProvided",
                  let lat = Double(metadata["reminderLatitude"] ?? ""),
                  let lon = Double(metadata["reminderLongitude"] ?? ""),
                  coordinate(lat, lon) else { throw CocoaError(.fileReadCorruptFile) }
        }
        if let iconData {
            guard let data = Data(base64Encoded: iconData),
                  let icon = try? JSONDecoder().decode(CardIcon.self, from: data),
                  icon.type != .image, icon.type != .drawing else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
    }

    static func received(_ data: Data, id: String) throws -> Self {
        var snapshot = try JSONDecoder().decode(Self.self, from: data)
        guard snapshot.id == id else { throw CocoaError(.fileReadCorruptFile) }
        snapshot.metadata = snapshot.metadata.filter { !localFields.contains($0.key) }
        try snapshot.validate()
        return snapshot
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        var portable = self
        portable.metadata = metadata.filter { !Self.localFields.contains($0.key) }
        return try encoder.encode(portable)
    }

    func apply(to card: CardModel, localKey: SymmetricKey, context: ModelContext) throws {
        try validate()
        guard card.id == id else { throw CocoaError(.fileReadCorruptFile) }
        guard let sealed = try AES.GCM.seal(Data(barcode.utf8), using: localKey).combined else {
            throw CocoaError(.fileWriteUnknown)
        }
        let isNew = card.payloadEncrypted.isEmpty
        let changedPin = ["reminderLatitude", "reminderLongitude", "reminderLocationSource"].contains {
            card.metadata[$0] != metadata[$0]
        }
        var device = card.metadata.filter { Self.localFields.contains($0.key) }
        // Automatic store reminders can be selected by title, brand or either
        // network identifier. Remote changes cannot extend consent to a new merchant.
        let changedMerchant = card.name != name || Set(card.networkIds) != Set(networkIds)
            || card.metadata["brandName"] != metadata["brandName"]
            || card.metadata["networkId"] != metadata["networkId"]
        if isNew || changedPin || changedMerchant {
            device["geofenceEnabled"] = "false"
        }

        card.name = name
        card.barcodeTypeRaw = format
        card.payloadEncrypted = sealed
        card.tags = tags
        card.networkIds = networkIds
        card.validFrom = validFrom
        card.validTo = validTo
        card.oneTime = oneTime
        card.usedAt = usedAt
        card.metadata = metadata.filter { !Self.localFields.contains($0.key) }.merging(device) { _, local in local }
        card.createdAt = createdAt
        card.archivedAt = archivedAt
        card.locationLatitude = locationLatitude
        card.locationLongitude = locationLongitude
        card.locationRadius = locationRadius
        card.locationName = locationName
        var existing: [String: CardLocation] = [:]
        for location in card.locations ?? [] where existing[location.id] == nil {
            existing[location.id] = location
        }
        card.locations = locations.map { value in
            if let location = existing.removeValue(forKey: value.id) {
                value.apply(to: location)
                return location
            }
            let location = value.model()
            context.insert(location)
            return location
        }
        for location in existing.values { context.delete(location) }
        let icon = card.getIcon()
        if icon?.type != .image && icon?.type != .drawing {
            card.iconName = iconName
            card.iconDataJSON = iconData
        }
    }
}
