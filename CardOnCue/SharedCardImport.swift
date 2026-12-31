import Foundation
import SwiftData

/// Commit the encrypted card and its local retry token in one save. Inbox
/// cleanup is independently retryable, including after a process exit.
@MainActor
enum SharedCardImport {
    static func saved(_ draft: SharedCardInbox.Draft, in context: ModelContext) throws -> CardModel? {
        let id = draft.id.uuidString
        return try context.fetch(FetchDescriptor<CardModel>()).first { $0.metadata["sharedImportID"] == id }
    }

    static func commit(_ draft: SharedCardInbox.Draft, in context: ModelContext, keys: KeychainService,
                       userID: String, name: String, code: String, format: BarcodeType,
                       memberID: String, networkIDs: [String]) throws -> CardModel {
        if let existing = try saved(draft, in: context) { return existing }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              FileManager.default.fileExists(atPath: draft.url.path) else {
            throw CocoaError(.validationMissingMandatoryProperty)
        }
        let key = try keys.keyForSavingCard(in: context)
        var metadata = ["sharedImportID": draft.id.uuidString, "geofenceEnabled": "false"]
        if !memberID.isEmpty { metadata["memberId"] = memberID }
        let card = try CardModel.createWithEncryptedPayload(
            userId: userID, name: title, barcodeType: format, payload: code, masterKey: key,
            networkIds: networkIDs, metadata: metadata
        )
        context.insert(card)
        do { try context.save() }
        catch { context.rollback(); throw error }
        return card
    }
}
