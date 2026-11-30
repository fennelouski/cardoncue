import Foundation
import CryptoKit

// Test-only migration prototype. No CloudKit, Keychain, or user data access.
struct CardEnvelope {
    enum ValidationError: Error { case unsupportedVersion, keyUnavailable }
    let version: Int
    let cardID: UUID
    let keyID: UUID
    let ciphertext: Data

    private static func context(_ cardID: UUID, _ keyID: UUID) -> Data {
        Data("CardOnCue card sync v1:\(cardID.uuidString):\(keyID.uuidString)".utf8)
    }

    static func migrate(legacy: Data, oldKey: SymmetricKey, cardID: UUID, keyID: UUID, syncKey: SymmetricKey) throws -> Self {
        let payload = try AES.GCM.open(AES.GCM.SealedBox(combined: legacy), using: oldKey)
        let sealed = try AES.GCM.seal(payload, using: syncKey, authenticating: context(cardID, keyID))
        guard let ciphertext = sealed.combined else { throw ValidationError.unsupportedVersion }
        return Self(version: 1, cardID: cardID, keyID: keyID, ciphertext: ciphertext)
    }

    func open(keys: [UUID: SymmetricKey]) throws -> Data {
        guard version == 1 else { throw ValidationError.unsupportedVersion }
        guard let key = keys[keyID] else { throw ValidationError.keyUnavailable }
        return try AES.GCM.open(AES.GCM.SealedBox(combined: ciphertext), using: key, authenticating: Self.context(cardID, keyID))
    }
}

@main struct Check {
    static func expectFailure(_ body: () throws -> Void) {
        var failed = false
        do { try body() } catch { failed = true }
        precondition(failed)
    }

    static func main() throws {
        let old = SymmetricKey(size: .bits256), new = SymmetricKey(size: .bits256), other = SymmetricKey(size: .bits256)
        let id = UUID(), keyID = UUID()
        let value = Data("00012345".utf8)
        let legacy = try AES.GCM.seal(value, using: old).combined!
        let migrated = try CardEnvelope.migrate(legacy: legacy, oldKey: old, cardID: id, keyID: keyID, syncKey: new)
        let opened = try migrated.open(keys: [keyID: new])
        let legacyOpened = try AES.GCM.open(AES.GCM.SealedBox(combined: legacy), using: old)
        precondition(opened == value)
        precondition(legacyOpened == value)
        expectFailure { _ = try migrated.open(keys: [:]) }
        expectFailure { _ = try migrated.open(keys: [keyID: other]) }
        expectFailure {
            _ = try CardEnvelope(version: 1, cardID: UUID(), keyID: keyID, ciphertext: migrated.ciphertext).open(keys: [keyID: new])
        }
        let wrongID = UUID()
        expectFailure {
            _ = try CardEnvelope(version: 1, cardID: id, keyID: wrongID, ciphertext: migrated.ciphertext).open(keys: [wrongID: new])
        }
        var corrupt = migrated.ciphertext
        corrupt[corrupt.startIndex + 12] ^= 1
        expectFailure {
            _ = try CardEnvelope(version: 1, cardID: id, keyID: keyID, ciphertext: corrupt).open(keys: [keyID: new])
        }
        expectFailure {
            _ = try CardEnvelope(version: 2, cardID: id, keyID: keyID, ciphertext: migrated.ciphertext).open(keys: [keyID: new])
        }
        expectFailure {
            _ = try CardEnvelope.migrate(legacy: legacy, oldKey: other, cardID: id, keyID: keyID, syncKey: new)
        }
        print("9 synthetic card envelope checks passed")
    }
}
