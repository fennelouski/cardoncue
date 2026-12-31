import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import SwiftData
import UniformTypeIdentifiers

private final class FixtureKeychain: KeychainService {
    var available: SymmetricKey?
    var locked = false
    var creations = 0
    override func getMasterKey() throws -> SymmetricKey? {
        if locked { throw KeychainError.unexpectedData }
        return available
    }
    override func generateAndStoreMasterKey() throws -> SymmetricKey {
        creations += 1
        let key = SymmetricKey(size: .bits256)
        available = key
        return key
    }
}

@main
struct CardOfflineChecks {
    enum Failure: Error { case checkFailed(String) }

    @MainActor
    static func main() throws {
        let arguments = CommandLine.arguments
        let folder = URL(fileURLWithPath: arguments[2], isDirectory: true)
        let schema = Schema([CardModel.self, CardLocation.self, SavedLocation.self])
        let config = ModelConfiguration(schema: schema, url: folder.appendingPathComponent("CardOnCue.store"), cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext
        let key = SymmetricKey(data: Data(repeating: 91, count: 32)) // synthetic test key only
        let wrongKey = SymmetricKey(data: Data(repeating: 99, count: 32))
        if arguments[1] == "write" {
            let keys = FixtureKeychain()
            let firstKey = try keys.keyForSavingCard(in: context)
            try expect(keys.keyForSavingCard(in: context) == firstKey && keys.creations == 1, "empty store provisions once")
            var draft = CompanionCardDraft()
            draft.name = "Fixture card"
            draft.code = "00012003"
            draft.accountNumber = "00009000"
            draft.membershipNumber = "0008"
            let saved = try draft.save(in: context, editing: nil) { key }
            try expect(saved.payloadEncrypted != Data(draft.code.utf8), "encrypted local payload")
            saved.metadata["unrelatedExistingField"] = "keep"
            try context.save()
        } else if arguments[1] == "edit" {
            let cards = try context.fetch(FetchDescriptor<CardModel>())
            try expect(cards.count == 1, "reopen persisted store")
            let card = cards[0]
            try expect(card.decryptPayload(masterKey: key) == "00012003", "original code")
            try expect((try? card.decryptPayload(masterKey: wrongKey)) == nil, "wrong key rejected")
            let ciphertext = card.payloadEncrypted
            let originalID = card.id
            var draft = CompanionCardDraft(card: card, readableCode: nil)
            try expect(!draft.canEditCode, "cannot replace inaccessible ciphertext")
            draft.name = "Updated card"
            draft.notes = "Manual edit while offline"
            try draft.save(in: context, editing: card) { throw Failure.checkFailed("unavailable key must not be read for metadata-only edit") }
            try expect(card.id == originalID && card.payloadEncrypted == ciphertext, "same card and preserved ciphertext")
        } else if arguments[1].hasSuffix("Share") {
            try shareChecks(arguments[1], folder: folder, context: context, key: key)
        } else if arguments[1] == "migrate" || arguments[1] == "verifyMigration" {
            try migrationChecks(source: context, folder: folder, sourceKey: key,
                                verifyOnly: arguments[1] == "verifyMigration")
        } else {
            let card = try context.fetch(FetchDescriptor<CardModel>())[0]
            try expect(card.name == "Updated card", "name edit survived process exit")
            try expect(card.metadata["note"] == "Manual edit while offline", "note survived")
            try expect(card.metadata["unrelatedExistingField"] == "keep", "unknown metadata preserved")
            let fields = CardIdentifierField.savedFields(in: card.metadata)
            try expect(fields.first(where: { $0.id == "membershipNumber" })?.value == "0008", "exact membership number")
            try expect(fields.first(where: { $0.id == "accountNumber" })?.value == "00009000", "exact account number")
            try expect(card.decryptPayload(masterKey: key) == "00012003", "original code still decrypts")
            try branchChecks()
            try inboxChecks(folder)
            try watchChecks(key: key)
        }
        print("PASS \(arguments[1])")
    }

    static func expect(_ value: @autoclosure () throws -> Bool, _ name: String) throws {
        if try !value() { throw Failure.checkFailed(name) }
    }

    @MainActor
    static func migrationChecks(source: ModelContext, folder: URL, sourceKey: SymmetricKey,
                                verifyOnly: Bool) throws {
        // Real isolated SwiftData stores, not the user's database or Keychain.
        // This exercises the snapshot transport primitive, not CloudKit or a
        // live migration. Both stores and keys are synthetic and disposable.
        let sourceCards = try source.fetch(FetchDescriptor<CardModel>())
        try expect(sourceCards.count == 1, "source still has exactly one card")
        let original = sourceCards[0]
        let originalCiphertext = original.payloadEncrypted
        try expect(original.decryptPayload(masterKey: sourceKey) == "00012003", "source code intact")
        let receiverKey = SymmetricKey(data: Data(repeating: 77, count: 32))
        let schema = Schema([CardModel.self, CardLocation.self, SavedLocation.self])
        let configuration = ModelConfiguration(schema: schema,
            url: folder.appendingPathComponent("Recovered.store"), cloudKitDatabase: .none)
        let receivingContainer = try ModelContainer(for: schema, configurations: [configuration])
        let receiving = receivingContainer.mainContext
        let expected = try CardCloudSnapshot(original, key: sourceKey).encoded()
        let snapshot = try JSONDecoder().decode(CardCloudSnapshot.self, from: expected)
        if !verifyOnly {
            let before = try receiving.fetch(FetchDescriptor<CardModel>())
            try expect(before.isEmpty, "fresh receiving store")
            let destination = CardModel(id: original.id, userId: "synthetic-second-account-local-id",
                                        name: "", barcodeType: .qr, payloadEncrypted: Data())
            receiving.insert(destination)
            try snapshot.apply(to: destination, localKey: receiverKey, context: receiving)
            destination.originalImageURL = "synthetic-local-only.jpg"
            try receiving.save()
            // Retry after a simulated acknowledgement gap: reuse the stable
            // card identity rather than creating duplicate or replacing source.
            let reloaded = try receiving.fetch(FetchDescriptor<CardModel>())
            try expect(reloaded.count == 1 && reloaded.first?.id == original.id, "stable migration identity")
            let again = reloaded[0]
            try snapshot.apply(to: again, localKey: receiverKey, context: receiving)
            try receiving.save()
        }
        let restored = try receiving.fetch(FetchDescriptor<CardModel>())
        try expect(restored.count == 1 && restored.first?.id == original.id, "exactly one restored card across retry/relaunch")
        let destination = restored[0]
        try expect(destination.decryptPayload(masterKey: receiverKey) == "00012003", "receiver uses its own key")
        try expect((try? destination.decryptPayload(masterKey: sourceKey)) == nil, "old key cannot decrypt rewrapped copy")
        try expect(destination.payloadEncrypted != originalCiphertext, "receiver ciphertext differs")
        try expect(destination.name == original.name && destination.metadata == original.metadata.merging(["geofenceEnabled": "false"]) { _, new in new }, "name and metadata exact")
        try expect(destination.originalImageURL == "synthetic-local-only.jpg", "receiver-only image path retained")
        try expect(destination.userId == "synthetic-second-account-local-id", "receiver-local identity retained")
        try expect(CardCloudSnapshot(destination, key: receiverKey).encoded() == expected, "snapshot round trip after actual store reopen")
        try expect(original.payloadEncrypted == originalCiphertext && original.decryptPayload(masterKey: sourceKey) == "00012003",
                   "original card was not migrated in place or overwritten")
        let sourceCount = try source.fetch(FetchDescriptor<CardModel>()).count
        try expect(sourceCount == 1, "source record preserved")
    }

    @MainActor
    static func shareChecks(_ phase: String, folder: URL, context: ModelContext, key: SymmetricKey) throws {
        let inbox = SharedCardInbox(directory: folder.appendingPathComponent("Inbox"))
        let keys = FixtureKeychain()
        if phase == "stageShare" {
            _ = try inbox.stage(attachment: folder.appendingPathComponent("private-original-name.png"))
        }
        let drafts = try inbox.items()
        try expect(drafts.count == 1, "one staged image survives deferral and interrupted cleanup")
        let draft = drafts[0]
        func commit() throws -> CardModel {
            try SharedCardImport.commit(draft, in: context, keys: keys, userID: "fixture", name: " Fixture ",
                                        code: "000SHARE42", format: .qr, memberID: "0001", networkIDs: [])
        }
        switch phase {
        case "stageShare":
            try expect((try? commit()) == nil && keys.creations == 0, "existing store cannot mint a replacement key")
            keys.locked = true
            try expect((try? commit()) == nil && keys.creations == 0, "locked store fails closed")
            try expect(context.fetch(FetchDescriptor<CardModel>()).count == 1, "failed import leaves store alone")
            try expect(inbox.items() == drafts, "keep image for retry")
        case "commitShare":
            keys.available = key
            let saved = try commit()
            try expect(saved.name == "Fixture" && !saved.isGeofenceEnabled, "reviewed name and no implicit reminder")
            try expect(saved.originalImageURL == nil, "no permanent share image")
            // Deliberately exit before removing the staged file.
        default:
            keys.locked = true
            let existing = try commit()
            try expect(existing.decryptPayload(masterKey: key) == "000SHARE42", "exact shared payload after relaunch")
            try expect(existing.metadata["memberId"] == "0001", "exact shared member ID")
            try expect(context.fetch(FetchDescriptor<CardModel>()).count == 2, "retry does not duplicate the card")
            try inbox.remove(draft)
            try inbox.remove(draft)
            try expect(inbox.items().isEmpty, "cleanup idempotent")
        }
    }

    @MainActor
    static func watchChecks(key: SymmetricKey) throws {
        let render = WatchRenderKey(payload: "000A", format: "qr")
        try expect(render != WatchRenderKey(payload: "000B", format: "qr"), "edited payload invalidates image")
        try expect(render != WatchRenderKey(payload: "000A", format: "code128"), "edited format invalidates image")
        try expect(WatchRenderKey(payload: "é", format: "qr") != WatchRenderKey(payload: "e\u{301}", format: "qr"),
                   "distinct payload bytes trigger a fresh image")
        let suite = "CardOnCue-Watch-Fixture-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("obsolete", forKey: "watchLastDisplayedCard")
        defaults.set("obsolete", forKey: "watchSyncedCards")
        let keys = FixtureKeychain()
        keys.available = key
        let a = try CardModel.createWithEncryptedPayload(userId: "fixture", name: "A", barcodeType: .qr,
                                                          payload: "000A", masterKey: key)
        let b = try CardModel.createWithEncryptedPayload(userId: "fixture", name: "B", barcodeType: .code128,
                                                          payload: "000B", masterKey: key)
        var wallet = WatchWallet(defaults: defaults)
        try expect(defaults.object(forKey: "watchLastDisplayedCard") == nil &&
                   defaults.object(forKey: "watchSyncedCards") == nil, "retire legacy plaintext Watch caches")
        func deliver() throws {
            try wallet.receive(WatchCardSnapshot.encode([a, b], keys: keys), defaults: defaults)
        }
        try deliver()
        wallet.select(b.id, defaults: defaults)
        wallet = WatchWallet(defaults: defaults)
        try deliver()
        try expect(wallet.selection == b.id && wallet.cards.count == 2, "reopen from latest paired context")
        b.payloadEncrypted = try AES.GCM.seal(Data("000EDIT".utf8), using: key).combined!
        try deliver()
        try expect(wallet.cards.last?.payload == "000EDIT", "updated code replaces selected card")
        let tap: [AnyHashable: Any] = ["action": "openCard", "cardId": b.id, "expiresAt": 2.0, "payload": "stale"]
        try expect(wallet.reminder(tap, now: 1) == b.id && wallet.reminder(tap, now: 2) == nil, "tap and expiry")
        for bad in [nil, Double.nan, Double.infinity] as [Double?] {
            var stale = tap
            stale["expiresAt"] = bad
            try expect(wallet.reminder(stale, now: 1) == nil, "expiry must exist and be finite")
        }
        try expect(wallet.reminder(["action": "startLiveActivity", "cardId": b.id, "payload": "old"], now: 1) == b.id
                   && wallet.cards.last?.payload == "000EDIT", "legacy reminders only select")
        keys.available = nil
        try expect((try? deliver()) == nil && wallet.cards.count == 2, "missing key cannot send false empty")
        keys.available = SymmetricKey(size: .bits256)
        try expect((try? deliver()) == nil && wallet.cards.count == 2, "wrong key cannot replace snapshot")
        keys.available = key
        try expect((try? WatchCardSnapshot.encode([a, a], keys: keys)) == nil, "duplicate IDs rejected")
        try expect((try? wallet.receive(Data([1]), defaults: defaults)) == nil && wallet.selection == b.id,
                   "invalid data preserves selection")
        b.archivedAt = .now
        try deliver()
        try expect(wallet.selection == a.id && wallet.cards.count == 1 && wallet.reminder(tap, now: 1) == nil,
                   "no archived card on Watch or stale tap")
        a.archivedAt = .now
        keys.locked = true
        try deliver()
        try expect(wallet.cards.isEmpty && wallet.selection == nil, "true empty wallet needs no key")
        wallet = WatchWallet(defaults: defaults)
        try deliver()
        try expect(wallet.cards.isEmpty && wallet.selection == nil, "no stale card after relaunch")
        a.archivedAt = nil
        keys.locked = false
        try deliver()
        try deliver()
        try expect(wallet.selection == a.id && wallet.cards.count == 1, "restore once across repeated snapshots")
        let saved = defaults.persistentDomain(forName: suite) ?? [:]
        try expect(saved.count == 1 && saved.values.first as? String == a.id, "only selection ID persisted")
        print("PASS Watch snapshot, key failure, edit, archive, restore, expiry and selection privacy")
    }

    static func branchChecks() throws {
        let now = Date(timeIntervalSince1970: 1000)
        let pin = BranchPresentationSession.Pin(latitude: 52, longitude: 4, accuracy: 12, capturedAt: now.addingTimeInterval(2))
        var single = BranchPresentationSession()
        single.begin(cardID: "local", merchant: "Fixture merchant", at: now)
        single.receiveForegroundPin(pin, receivedAt: now.addingTimeInterval(2))
        single.end(cardID: "local", at: now.addingTimeInterval(10))
        try expect(single.candidate(now: now.addingTimeInterval(15), isOrdinaryForegroundBrowsing: true) == nil, "never ask immediately")
        try expect(single.candidate(now: now.addingTimeInterval(50), isOrdinaryForegroundBrowsing: false) == nil, "never ask outside browsing")
        try expect(single.candidate(now: now.addingTimeInterval(50), isOrdinaryForegroundBrowsing: true) != nil, "one short presentation")
        var multiple = single
        multiple.begin(cardID: "another", merchant: "Other merchant", at: now.addingTimeInterval(13))
        multiple.end(cardID: "another", at: now.addingTimeInterval(20))
        try expect(multiple.candidate(now: now.addingTimeInterval(80), isOrdinaryForegroundBrowsing: true) == nil, "multiple cards")
        var denied = BranchPresentationSession()
        denied.begin(cardID: "local", merchant: "Fixture merchant", at: now)
        denied.end(cardID: "local", at: now.addingTimeInterval(8))
        try expect(denied.candidate(now: now.addingTimeInterval(50), isOrdinaryForegroundBrowsing: true) == nil, "denied/unavailable location")
        var long = BranchPresentationSession()
        long.begin(cardID: "local", merchant: "Fixture merchant", at: now)
        long.receiveForegroundPin(pin, receivedAt: now.addingTimeInterval(2))
        long.end(cardID: "local", at: now.addingTimeInterval(70))
        try expect(long.candidate(now: now.addingTimeInterval(110), isOrdinaryForegroundBrowsing: true) == nil, "long appearance")
        single.invalidate()
        try expect(single.candidate(now: now.addingTimeInterval(50), isOrdinaryForegroundBrowsing: true) == nil, "background invalidation")
        typealias Packet = BranchPresentationSession.UnverifiedContribution
        try expect(Packet(confirmedMerchant: "Test", confirmedLatitude: 52, confirmedLongitude: 4, explicitConsent: false) == nil, "mandatory distinct contribution consent")
        let consented = Packet(confirmedMerchant: "Test", confirmedLatitude: 52, confirmedLongitude: 4, explicitConsent: true)!
        let fields = try JSONSerialization.jsonObject(with: JSONEncoder().encode(consented)) as! [String: Any]
        try expect(Set(fields.keys) == ["merchant", "latitude", "longitude"], "no card or telemetry data in packet")
    }

    static func inboxChecks(_ folder: URL) throws {
        let sample = folder.appendingPathComponent("private-original-name.png")
        let context = CGContext(data: nil, width: 12, height: 12, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1); context.fill(CGRect(x: 0, y: 0, width: 12, height: 12))
        let png = CGImageDestinationCreateWithURL(sample as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(png, context.makeImage()!, nil)
        try expect(CGImageDestinationFinalize(png), "make synthetic PNG")
        let inbox = SharedCardInbox(directory: folder.appendingPathComponent("Inbox"))
        let staged = try inbox.stage(attachment: sample)
        try expect(staged.url.lastPathComponent == staged.id.uuidString + ".jpg", "staged path avoids source filename")
        try expect(inbox.items() == [staged], "durable staged image readable by second inbox instance")
        let decoder = CGImageSourceCreateWithURL(staged.url as CFURL, nil)!
        let properties = CGImageSourceCopyPropertiesAtIndex(decoder, 0, nil) as! [String: Any]
        try expect(properties[kCGImagePropertyGPSDictionary as String] == nil, "no embedded GPS metadata")
        let bad = folder.appendingPathComponent("invalid.png")
        try Data([0x01, 0x02, 0x03]).write(to: bad)
        try expect((try? inbox.stage(attachment: bad)) == nil, "reject invalid image")
        try inbox.remove(staged)
        try expect(inbox.items().isEmpty, "explicit removal")
    }
}
