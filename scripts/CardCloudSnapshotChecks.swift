import CryptoKit
import Foundation

@main struct SnapshotChecks {
    static func main() throws {
        var count = 0
        func check(_ condition: @autoclosure () -> Bool, _ label: String) {
            guard condition() else { fatalError("FAIL: \(label)") }
            count += 1
        }
        func mustFail(_ label: String, _ body: () throws -> Void) {
            do {
                try body()
                fatalError("Expected failure: \(label)")
            } catch { count += 1 }
        }

        let leftKey = SymmetricKey(size: .bits256)
        let rightKey = SymmetricKey(size: .bits256)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let first = UUID().uuidString, second = UUID().uuidString
        let left = try CardModel.createWithEncryptedPayload(userId: "synthetic-local",
                         name: "Preview Fixture", barcodeType: .code128, payload: "000PREVIEW42",
                         masterKey: leftKey, tags: ["Test", "Family"], networkIds: ["synthetic-network"],
                         validFrom: now, validTo: now.addingTimeInterval(3600), oneTime: true,
                         metadata: ["personName": "Synthetic", "pin": "0000"], iconName: "cart")
        left.createdAt = now; left.usedAt = now.addingTimeInterval(100); left.archivedAt = now.addingTimeInterval(200)
        left.locationLatitude = 52.0; left.locationLongitude = 4.0
        left.locationName = "Synthetic branch"; left.locationRadius = 150
        left.locations = [
            CardLocation(id: second, latitude: 52.2, longitude: 4.3, name: "Second branch", address: "Synthetic only", radius: 80),
            CardLocation(id: first, latitude: 52.0, longitude: 4.0, name: "First branch", networkId: "synthetic-network")
        ]
        left.setIcon(.emoji("🧪"))
        let snapshot = try CardCloudSnapshot(left, key: leftKey).encoded()
        let decoded = try JSONDecoder().decode(CardCloudSnapshot.self, from: snapshot)
        let right = CardModel(id: left.id, userId: "synthetic-other-device", name: "", barcodeType: .qr,
                              payloadEncrypted: Data())
        right.originalImageURL = "synthetic-local-original.jpg"; right.processedImageURL = "synthetic-processed.jpg"
        right.croppedBarcodeImageURL = "synthetic-cropped.jpg"; right.drawingDataURL = "synthetic-drawing"
        right.isGeofenceActive = true; right.prefersCroppedBarcode = true
        let matching = CardLocation(id: first, latitude: 0, longitude: 0, name: "Old")
        matching.isGeofenceActive = true
        let unrelated = CardLocation(latitude: 1, longitude: 1, name: "Stale")
        right.locations = [matching, unrelated]
        try decoded.apply(to: right, localKey: rightKey, context: ModelContext())
        let decodedRight = try right.decryptPayload(masterKey: rightKey)
        check(decodedRight == "000PREVIEW42", "leading zeros and format")
        check(left.payloadEncrypted != right.payloadEncrypted, "different device encryption")
        check((try? right.decryptPayload(masterKey: leftKey)) == nil, "wrong local key cannot decrypt")
        check(right.name == left.name && right.barcodeType == .code128, "name and code type")
        check(right.tags == left.tags && right.networkIds == left.networkIds, "tags and network IDs")
        check(right.metadata == left.metadata.merging(["geofenceEnabled": "false"]) { _, new in new },
              "exact metadata plus a disabled receiver reminder")
        check(right.validFrom == left.validFrom && right.validTo == left.validTo && right.oneTime, "validity and one-time semantics")
        check(right.usedAt == left.usedAt && right.archivedAt == left.archivedAt && right.createdAt == left.createdAt, "usage archived and created dates")
        check(right.locationLatitude == 52.0 && right.locationLongitude == 4.0 && right.locationRadius == 150 && right.locationName == "Synthetic branch", "primary pin")
        check(right.locations?.count == 2 && right.locations?.contains(where: { $0.id == unrelated.id }) == false, "exact branch set")
        check(right.locations?.first(where: { $0.id == first }) === matching && matching.isGeofenceActive && matching.name == "First branch", "reuse branch identity, preserve local monitoring")
        check(right.getIcon()?.value == "🧪" && right.getIcon()?.type == .emoji, "scalar icon restored")
        check(right.userId == "synthetic-other-device", "device-local user identity retained")
        check(right.originalImageURL == "synthetic-local-original.jpg" && right.processedImageURL == "synthetic-processed.jpg" && right.croppedBarcodeImageURL == "synthetic-cropped.jpg" && right.drawingDataURL == "synthetic-drawing", "device-local attachments retained")
        check(right.isGeofenceActive && right.prefersCroppedBarcode, "local permission/display state retained")
        let reEncoded = try CardCloudSnapshot(right, key: rightKey).encoded()
        check(reEncoded == snapshot, "stable snapshot identity and deterministic branch order")

        // A legacy sender may include old per-device fields. Neither a Share
        // retry token nor consent can be supplied by another device.
        left.metadata["sharedImportID"] = "synthetic-source-import"
        left.metadata["serverCardId"] = "synthetic-source-server"
        left.isGeofenceEnabled = true
        let portable = try CardCloudSnapshot(left, key: leftKey)
        check(portable.metadata == decoded.metadata, "strip local identifiers and consent on export")
        var legacy = decoded
        legacy.metadata = left.metadata
        let legacyBytes = try JSONEncoder().encode(legacy)
        let filtered = try CardCloudSnapshot.received(legacyBytes, id: left.id)
        check(filtered.metadata == decoded.metadata, "ignore legacy inbound private fields")
        mustFail("outer record ID must match") { _ = try CardCloudSnapshot.received(legacyBytes, id: first) }
        right.metadata["sharedImportID"] = "receiver-import"
        right.metadata["serverCardId"] = "receiver-server"
        try legacy.apply(to: right, localKey: rightKey, context: ModelContext())
        check(right.metadata["sharedImportID"] == "receiver-import" && right.metadata["serverCardId"] == "receiver-server",
              "preserve receiver import and local reporting identity")
        check(!right.isGeofenceEnabled, "sender cannot enable recipient's reminders")
        right.isGeofenceEnabled = true
        legacy.metadata["geofenceEnabled"] = "false"
        try legacy.apply(to: right, localKey: rightKey, context: ModelContext())
        check(right.isGeofenceEnabled, "unchanged pin retains independent local opt-in")
        for field in ["name", "brandName", "networkId", "networkIds"] {
            var merchant = legacy
            if field == "name" { merchant.name = "Bonuskaart" }
            else if field == "networkIds" { merchant.networkIds = ["different"] }
            else { merchant.metadata[field] = "different" }
            right.isGeofenceEnabled = true
            try merchant.apply(to: right, localKey: rightKey, context: ModelContext())
            check(!right.isGeofenceEnabled, "remote merchant edit requires local consent for " + field)
            try legacy.apply(to: right, localKey: rightKey, context: ModelContext())
        }
        right.isGeofenceEnabled = true
        legacy.metadata["reminderLatitude"] = "52.0"
        legacy.metadata["reminderLongitude"] = "4.2"
        legacy.metadata["reminderLocationSource"] = "userProvided"
        try legacy.apply(to: right, localKey: rightKey, context: ModelContext())
        check(!right.isGeofenceEnabled && right.confirmedReminderTarget?.longitude == 4.2,
              "a new private pin transfers without permission")
        legacy.metadata["reminderLatitude"] = "nan"
        mustFail("reject nonfinite reminder") { try legacy.apply(to: right, localKey: rightKey, context: ModelContext()) }
        check(right.confirmedReminderTarget?.latitude == 52, "invalid pin leaves prior pin intact")

        // Existing custom image and drawing paths must never be replaced by a remote scalar icon.
        right.setIcon(.image("synthetic-local-icon.jpg"))
        try decoded.apply(to: right, localKey: rightKey, context: ModelContext())
        check(right.getIcon()?.type == .image && right.getIcon()?.value == "synthetic-local-icon.jpg", "local image icon retained")
        let fileBacked = try CardCloudSnapshot(right, key: rightKey)
        check(fileBacked.iconData == nil, "file-backed icon omitted from transfer")
        right.setIcon(.drawing("synthetic-local-drawing"))
        try decoded.apply(to: right, localKey: rightKey, context: ModelContext())
        check(right.getIcon()?.type == .drawing && right.getIcon()?.value == "synthetic-local-drawing", "local drawing icon retained")

        // Reject malformed snapshot before modifying a previously valid target.
        let priorPayload = right.payloadEncrypted, priorName = right.name
        let priorLocations = right.locations?.map(\.id)
        var malformed = decoded
        malformed.schema = 99
        mustFail("unknown schema") { try malformed.apply(to: right, localKey: rightKey, context: ModelContext()) }
        malformed = decoded; malformed.id = UUID().uuidString
        mustFail("wrong card identity") { try malformed.apply(to: right, localKey: rightKey, context: ModelContext()) }
        malformed = decoded; malformed.format = "unknown"
        mustFail("unknown barcode format") { try malformed.apply(to: right, localKey: rightKey, context: ModelContext()) }
        malformed = decoded; malformed.locations.append(malformed.locations[0])
        mustFail("duplicate branch IDs") { try malformed.apply(to: right, localKey: rightKey, context: ModelContext()) }
        malformed = decoded; malformed.locationLatitude = 91
        mustFail("invalid latitude") { try malformed.apply(to: right, localKey: rightKey, context: ModelContext()) }
        malformed = decoded; malformed.locationLongitude = nil
        mustFail("incomplete coordinate pair") { try malformed.apply(to: right, localKey: rightKey, context: ModelContext()) }
        malformed = decoded; malformed.locations[0].longitude = 181
        mustFail("invalid branch longitude") { try malformed.apply(to: right, localKey: rightKey, context: ModelContext()) }
        malformed = decoded; malformed.locations[0].radius = -.infinity
        mustFail("invalid branch radius") { try malformed.apply(to: right, localKey: rightKey, context: ModelContext()) }
        malformed = decoded; malformed.iconData = "not-base64!"
        mustFail("malformed icon payload") { try malformed.apply(to: right, localKey: rightKey, context: ModelContext()) }
        let injected = Data("{\"type\":\"image\",\"value\":\"/synthetic/private/file\"}".utf8).base64EncodedString()
        malformed = decoded; malformed.iconData = injected
        mustFail("remote file path not allowed") { try malformed.apply(to: right, localKey: rightKey, context: ModelContext()) }
        let injectedDrawing = Data("{\"type\":\"drawing\",\"value\":\"/synthetic/private/drawing\"}".utf8).base64EncodedString()
        malformed = decoded; malformed.iconData = injectedDrawing
        mustFail("remote drawing path not allowed") { try malformed.apply(to: right, localKey: rightKey, context: ModelContext()) }
        check(right.payloadEncrypted == priorPayload && right.name == priorName && right.locations?.map(\.id) == priorLocations && right.getIcon()?.type == .drawing, "all rejected snapshots leave local card intact")
        mustFail("wrong source key") { _ = try CardCloudSnapshot(left, key: rightKey) }
        print("PASS \(count) synthetic actual card snapshot checks (no real data, CloudKit, Keychain or production sync)")
    }
}
