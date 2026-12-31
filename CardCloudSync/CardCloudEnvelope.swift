import CryptoKit
import Foundation
import Security

/// A new device writes under its own immutable ID. Remote records carry the
/// writer's ID, never the key. A lookup miss never provisions a replacement.
protocol CardCloudKeyStore {
    func find(account: String, id: UUID) throws -> SymmetricKey?
    func add(account: String, id: UUID, key: SymmetricKey) throws
}

struct CardCloudEnvelope: Codable {
    enum Failure: Error { case waitingForKey, invalidEnvelope }
    private let version: Int
    private let keyID: UUID
    private let sealed: Data

    private static func context(account: String, record: String, keyID: UUID, deleted: Bool) throws -> Data {
        guard !account.isEmpty, UUID(uuidString: record) != nil else { throw Failure.invalidEnvelope }
        return Data("CardOnCue.snapshot.v2/\(account)/\(record)/\(keyID.uuidString)/\(deleted ? 1 : 0)".utf8)
    }

    static func encode(_ payload: Data?, record: String, writer: UUID, account: String,
                       keys: CardCloudKeyStore) throws -> Data {
        guard let key = try keys.find(account: account, id: writer) else { throw Failure.waitingForKey }
        guard key.bitCount == 256, payload?.isEmpty != true else { throw Failure.invalidEnvelope }
        let context = try context(account: account, record: record, keyID: writer, deleted: payload == nil)
        let box = try AES.GCM.seal(payload ?? Data(), using: key, authenticating: context)
        guard let sealed = box.combined else { throw Failure.invalidEnvelope }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(Self(version: 2, keyID: writer, sealed: sealed))
    }

    static func decode(_ data: Data, record: String, deleted: Bool, account: String,
                       keys: CardCloudKeyStore) throws -> Data? {
        let envelope = try PropertyListDecoder().decode(Self.self, from: data)
        guard envelope.version == 2 else { throw Failure.invalidEnvelope }
        let context = try context(account: account, record: record, keyID: envelope.keyID, deleted: deleted)
        guard let key = try keys.find(account: account, id: envelope.keyID) else { throw Failure.waitingForKey }
        guard key.bitCount == 256 else { throw Failure.invalidEnvelope }
        let box = try AES.GCM.SealedBox(combined: envelope.sealed)
        let bytes = try AES.GCM.open(box, using: key, authenticating: context)
        guard bytes.isEmpty == deleted else { throw Failure.invalidEnvelope }
        return deleted ? nil : bytes
    }
}

#if DEBUG
/// Available only to an explicitly opted-in development build. The service
/// and account namespace are distinct from every device-local master key.
final class PreviewCloudKeys: CardCloudKeyStore {
    // This instance lives for one verified foreground pass only.
    private var resolved: [String: [UUID: SymmetricKey]] = [:]
    private func query(account: String, id: UUID) throws -> [String: Any] {
        guard KeychainService.sealedPreview, !account.isEmpty else { throw CardCloudEnvelope.Failure.invalidEnvelope }
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "app.cardoncue.CardOnCue.preview.writer.v2." + account,
            kSecAttrAccount as String: id.uuidString,
            kSecAttrSynchronizable as String: true,
            kSecUseDataProtectionKeychain as String: true
        ]
    }

    func find(account: String, id: UUID) throws -> SymmetricKey? {
        if let existing = resolved[account]?[id] { return existing }
        var request = try query(account: account, id: id)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainService.KeychainError.unhandledError(status: status) }
        guard let data = result as? Data, data.count == 32 else { throw KeychainService.KeychainError.unexpectedData }
        let key = SymmetricKey(data: data)
        resolved[account, default: [:]][id] = key
        return key
    }

    func add(account: String, id: UUID, key: SymmetricKey) throws {
        var request = try query(account: account, id: id)
        request[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        request[kSecValueData as String] = key.dataRepresentation
        let status = SecItemAdd(request as CFDictionary, nil)
        // An unexpected collision is not permission to overwrite another writer.
        guard status == errSecSuccess else { throw KeychainService.KeychainError.unhandledError(status: status) }
    }
}
#endif
