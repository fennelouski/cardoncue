import CryptoKit
import SwiftData

extension KeychainService {
    /// A missing key on an upgrade or restore is a recovery event. Only a
    /// successfully opened empty library can provision a new device key.
    @MainActor
    func keyForSavingCard(in context: ModelContext) throws -> SymmetricKey {
        if let existing = try getMasterKey() { return existing }
        var descriptor = FetchDescriptor<CardModel>()
        descriptor.fetchLimit = 1
        guard try context.fetch(descriptor).isEmpty else { throw KeychainError.itemNotFound }
        return try generateAndStoreMasterKey()
    }
}
