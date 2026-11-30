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
        metadata = card.metadata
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
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(self)
    }

    func apply(to card: CardModel, localKey: SymmetricKey, context: ModelContext) throws {
        guard schema == 1, card.id == id, BarcodeType(rawValue: format) != nil,
              Set(locations.map(\.id)).count == locations.count else {
            throw CocoaError(.fileReadCorruptFile)
        }
        guard let sealed = try AES.GCM.seal(Data(barcode.utf8), using: localKey).combined else {
            throw CocoaError(.fileWriteUnknown)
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
        card.metadata = metadata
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
