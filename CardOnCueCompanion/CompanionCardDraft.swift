import CryptoKit
import Foundation
import SwiftData

struct CompanionCardDraft {
    var name: String = ""
    var code: String = ""
    var format: BarcodeType = .qr
    var tags: String = ""
    var notes: String = ""
    var accountNumber: String = ""
    var membershipNumber: String = ""
    var memberID: String = ""
    var cardNumber: String = ""
    var pin: String = ""
    private var codeUnavailable = false

    init(card: CardModel? = nil, readableCode: String? = nil) {
        guard let card else { return }
        name = card.name
        code = readableCode ?? ""
        codeUnavailable = readableCode == nil && !card.payloadEncrypted.isEmpty
        format = card.barcodeType
        tags = card.tags.joined(separator: ", ")
        notes = card.metadata["note"] ?? ""
        accountNumber = card.metadata["accountNumber"] ?? ""
        membershipNumber = card.metadata["membershipNumber"] ?? ""
        memberID = card.metadata["memberId"] ?? ""
        cardNumber = card.metadata["cardNumber"] ?? ""
        pin = card.metadata["pin"] ?? ""
    }

    var canEditCode: Bool { !codeUnavailable }
    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            (codeUnavailable || !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    @MainActor
    @discardableResult
    func save(in context: ModelContext, editing card: CardModel?, key: () throws -> SymmetricKey) throws -> CardModel {
        guard isValid else { throw CocoaError(.validationMissingMandatoryProperty) }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedTags = tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        // Keep current ciphertext when editing other fields, even if the originating key is absent.
        let encrypted: CardModel?
        if codeUnavailable || (card != nil && code == (try? card?.decryptPayload(masterKey: key())) && format == card?.barcodeType) {
            encrypted = nil
        } else {
            encrypted = try CardModel.createWithEncryptedPayload(
                userId: card?.userId ?? Self.deviceOwner, name: title,
                barcodeType: format, payload: code, masterKey: key()
            )
        }
        guard let result = card ?? encrypted else { throw CocoaError(.fileWriteUnknown) }
        result.name = title
        result.tags = normalizedTags
        if let encrypted {
            result.payloadEncrypted = encrypted.payloadEncrypted
            result.barcodeType = format
        }
        for (field, value) in [("note", notes), ("accountNumber", accountNumber), ("membershipNumber", membershipNumber),
                               ("memberId", memberID), ("cardNumber", cardNumber), ("pin", pin)] {
            result.setMetadata(value.isEmpty ? nil : value, for: field)
        }
        if card == nil { context.insert(result) }
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        return result
    }

    private static var deviceOwner: String {
        if let saved = UserDefaults.standard.string(forKey: "localUserId"), !saved.isEmpty { return saved }
        let generated = UUID().uuidString
        UserDefaults.standard.set(generated, forKey: "localUserId")
        return generated
    }
}
