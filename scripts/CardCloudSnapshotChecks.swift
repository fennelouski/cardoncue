import CryptoKit
import Foundation

@main struct SnapshotChecks {
    static func main() throws {
        let leftKey = SymmetricKey(size: .bits256)
        let rightKey = SymmetricKey(size: .bits256)
        let left = try CardModel.createWithEncryptedPayload(userId: "synthetic-local",
                         name: "Preview Fixture", barcodeType: .qr, payload: "000PREVIEW42",
                         masterKey: leftKey, tags: ["Test"], iconName: "cart")
        left.locations = [
            CardLocation(id: UUID().uuidString, latitude: 52.0, longitude: 4.0, name: "Test branch")
        ]
        let snapshot = try CardCloudSnapshot(left, key: leftKey).encoded()
        let decoded = try JSONDecoder().decode(CardCloudSnapshot.self, from: snapshot)
        let right = CardModel(id: left.id, userId: "", name: "", barcodeType: .qr,
                              payloadEncrypted: Data())
        try decoded.apply(to: right, localKey: rightKey, context: ModelContext())
        let decodedRight = try right.decryptPayload(masterKey: rightKey)
        precondition(decodedRight == "000PREVIEW42")
        precondition(left.payloadEncrypted != right.payloadEncrypted)
        precondition((try? right.decryptPayload(masterKey: leftKey)) == nil)
        precondition(right.locations?.first?.name == "Test branch")
        let reEncoded = try CardCloudSnapshot(right, key: rightKey).encoded()
        precondition(reEncoded == snapshot)
        print("PASS: synthetic card snapshot round-trip with different local encryption keys")
    }
}
