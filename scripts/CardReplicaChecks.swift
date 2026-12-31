import CryptoKit
import Foundation
import SwiftData

/// In-memory test doubles for the two external systems only. The stores, journal,
/// content encryption, snapshot application and foreground merge are production code.
private final class FixtureKeyRing: CardCloudKeyStore {
    private var values: [String: [UUID: SymmetricKey]] = [:]
    var count: Int { values.values.map(\.count).reduce(0, +) }

    func find(account: String, id: UUID) throws -> SymmetricKey? { values[account]?[id] }
    func add(account: String, id: UUID, key: SymmetricKey) throws {
        precondition(values[account]?[id] == nil)
        values[account, default: [:]][id] = key
    }
    func receive(from other: FixtureKeyRing) {
        for (account, bucket) in other.values {
            for (id, key) in bucket { values[account, default: [:]][id] = key }
        }
    }
}

private enum Interruption: Error { case lostReply, accountChanged }

@MainActor private final class FixtureServer {
    var records: [String: CardCloudSync.WireRecord] = [:]
    var writes = 0
    var loseNextReply = false
    var rejectNextWrite = false
    var afterSave: (() throws -> Void)?
    func put(id: String, record: CardCloudSync.WireRecord) throws -> Bool {
        if rejectNextWrite { rejectNextWrite = false; return false }
        precondition(record.data != nil, "even tombstones need authentication")
        records[id] = record
        writes += 1
        try afterSave?()
        if loseNextReply { loseNextReply = false; throw Interruption.lostReply }
        return true
    }
}

@MainActor private final class Device {
    let localKey: SymmetricKey
    let ring = FixtureKeyRing()
    let store: ModelContainer
    let journalURL: URL
    let account = "synthetic-account"
    var context: ModelContext { store.mainContext }
    var permitted = true

    init(_ name: String, at folder: URL, key: SymmetricKey = SymmetricKey(size: .bits256)) throws {
        localKey = key
        let schema = Schema([CardModel.self, CardLocation.self, SavedLocation.self, CardCloudDeletion.self])
        let config = ModelConfiguration(schema: schema, url: folder.appendingPathComponent(name + ".store"),
                                        cloudKitDatabase: .none)
        store = try ModelContainer(for: schema, configurations: [config])
        journalURL = folder.appendingPathComponent(name + ".journal")
    }

    func journal() throws -> CardCloudJournal {
        try CardCloudJournal.open(at: journalURL, account: account, key: localKey, binding: nil)
    }

    func pass(_ server: FixtureServer) async throws -> CardCloudSync.Activity {
        let sync = CardCloudSync()
        return try await sync.apply(server.records, store: store, journal: journal(), at: journalURL, key: localKey,
                                    keys: ring, verify: {
            guard self.permitted else { throw Interruption.accountChanged }
        }, upload: { id, record in try server.put(id: id, record: record) })
    }

    func cards() throws -> [CardModel] { try context.fetch(FetchDescriptor<CardModel>()) }
}

@main struct CardReplicaChecks {
    // Only synthetic data. This test uses a known test key in two processes.
    private static let legacyKey = SymmetricKey(data: Data(repeating: 0x5a, count: 32))
    private static let code = "000SYNTHETIC-42"

    @MainActor private static func originalStore(_ directory: URL) throws -> ModelContainer {
        let schema = Schema([CardModel.self, CardLocation.self, SavedLocation.self])
        let config = ModelConfiguration(schema: schema, url: directory.appendingPathComponent("source.store"),
                                        cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [config])
    }

    @MainActor static func main() async throws {
        let args = CommandLine.arguments
        #if DEBUG
        precondition(CardCloudSync.isPreviewEnabled == (args.contains("--cardoncue-sealed-preview") ||
                                                        args.contains("--cardoncue-icloud-preview")))
        precondition(KeychainService.sealedPreview == args.contains("--cardoncue-sealed-preview"))
        #else
        precondition(!CardCloudSync.isPreviewEnabled && !KeychainService.sealedPreview)
        #endif
        if args.contains("--gate-only") {
            #if DEBUG
            let configuration = "Debug"
            #else
            let configuration = "Release"
            #endif
            let flag = args.first { $0.hasPrefix("--cardoncue-") } ?? "default"
            print("PASS \(configuration) \(flag) enabled=\(CardCloudSync.isPreviewEnabled) sealed=\(KeychainService.sealedPreview)")
            return
        }
        let folder = URL(fileURLWithPath: args[1], isDirectory: true)
        let legacy = folder.appendingPathComponent("legacy", isDirectory: true)
        if args.contains("--seed-legacy") {
            try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: false)
            let store = try originalStore(legacy)
            let card = try CardModel.createWithEncryptedPayload(
                userId: "fixture-local", name: "Synthetic branch card", barcodeType: .qr, payload: code,
                masterKey: legacyKey, tags: ["Fixture"], metadata: ["sharedImportID": "local-token",
                    "pin": "0042", "reminderLatitude": "52.1", "reminderLongitude": "4.1",
                    "reminderLocationSource": "userProvided", "geofenceEnabled": "true"])
            store.mainContext.insert(card)
            try store.mainContext.save()
            print("PASS original three-model SwiftData fixture saved in a separate process")
            return
        }
        // Copy the entire closed synthetic store, including any SQLite sidecars.
        // No open store or user library is ever copied by the app.
        let staged = folder.appendingPathComponent("staged", isDirectory: true)
        try FileManager.default.copyItem(at: legacy, to: staged)
        let a = try Device("source", at: staged, key: legacyKey)
        let b = try Device("receiver", at: folder)
        let cloud = FixtureServer()
        var count = 0
        func check(_ ok: Bool, _ label: String) {
            precondition(ok, label)
            count += 1
        }
        func reject(_ body: () throws -> Void) {
            do { try body(); fatalError("unexpected acceptance") } catch { count += 1 }
        }
        let imported = try a.cards()
        check(imported.count == 1, "staged schema upgrade loads exactly one identity")
        let source = imported[0]
        let original = source.payloadEncrypted
        let id = source.id
        check(try source.decryptPayload(masterKey: legacyKey) == code, "staged copy uses the original key")
        check(try a.context.fetchCount(FetchDescriptor<CardCloudDeletion>()) == 0,
              "schema upgrade never invents user deletion intent")
        cloud.loseNextReply = true
        do { _ = try await a.pass(cloud); fatalError("reply should be lost") } catch Interruption.lostReply {}
        let queued = try a.journal()
        check(queued.pending[id] != nil && cloud.writes == 1, "write-ahead intent survives missed acknowledgement")
        let firstWriter = queued.writerID!
        let first = cloud.records[id]!.data!
        for value in [code, "local-token", "Synthetic branch card", source.id] {
            check(first.range(of: Data(value.utf8)) == nil, "no plain card data in transfer body")
        }
        do { _ = try await b.pass(cloud); fatalError("missing writer key") }
        catch CardCloudEnvelope.Failure.waitingForKey {}
        check(try b.cards().isEmpty && b.ring.count == 0, "no replacement key or placeholder")
        source.name = "Newer local edit"
        try a.context.save()
        check(try await a.pass(cloud) == .synced && cloud.writes == 2, "rebase later edit on exact committed first write")
        check(try a.journal().writerID == firstWriter && a.ring.count == 1, "reuse original immutable writer ID")
        check(try await a.pass(cloud) == .synced && cloud.writes == 2, "idempotent retry")
        check(source.payloadEncrypted == original && source.metadata["sharedImportID"] == "local-token",
              "original library ciphertext and local identity retained")
        // Simulate another writer provisioning before the first writer's key arrives.
        var bState = try b.journal()
        let secondWriter = try bState.writer(using: b.ring)
        try bState.save(at: b.journalURL, key: b.localKey)
        check(secondWriter != firstWriter, "independent provisioning uses distinct IDs")
        b.ring.receive(from: a.ring)
        check(try await b.pass(cloud) == .synced && cloud.writes == 2, "delayed key unblocks receiver")
        let cards = try b.cards()
        check(cards.count == 1 && cards[0].id == id, "one copy by original identity")
        let copy = cards[0]
        check(try copy.decryptPayload(masterKey: b.localKey) == code && copy.payloadEncrypted != original,
              "independent device key and exact code")
        check(copy.metadata["sharedImportID"] == nil && !copy.isGeofenceEnabled &&
              copy.confirmedReminderTarget?.latitude == 52.1 && copy.metadata["pin"] == "0042",
              "private fields and branch transfer without consent or retry identity")
        copy.archivedAt = Date(timeIntervalSince1970: 1234)
        try b.context.save()
        check(try await b.pass(cloud) == .synced && cloud.writes == 3, "archive from receiver")
        do { _ = try await a.pass(cloud); fatalError("missing second key") }
        catch CardCloudEnvelope.Failure.waitingForKey {}
        check(source.archivedAt == nil, "missing key leaves sender unchanged")
        a.ring.receive(from: b.ring)
        check(try await a.pass(cloud) == .synced && source.archivedAt == copy.archivedAt,
              "apply archive after key arrives")
        check(source.metadata["sharedImportID"] == "local-token" && source.isGeofenceEnabled,
              "receiver changes never replace device consent")
        source.archivedAt = nil
        try a.context.save()
        cloud.afterSave = {
            source.name = "Changed during request"
            try a.context.save()
        }
        check(try await a.pass(cloud) == .queued, "in-flight edit cannot report synced")
        cloud.afterSave = nil
        check(try await a.pass(cloud) == .synced, "foreground retries latest edit")
        check(try await b.pass(cloud) == .synced && copy.archivedAt == nil && copy.name == source.name, "restore")
        copy.name = "Private offline edit"
        try b.context.save()
        b.permitted = false
        let before = cloud.writes
        do { _ = try await b.pass(cloud); fatalError("account changed") } catch Interruption.accountChanged {}
        check(cloud.writes == before, "account switch cannot send")
        b.permitted = true
        cloud.rejectNextWrite = true
        check(try await b.pass(cloud) == .conflicts(1) && cloud.writes == before, "conditional save rejected")
        // Restore the same sidecar alongside an empty database. An absent
        // row without a committed user action cannot erase the peer copy.
        let missing = try Device("store-loss", at: folder)
        missing.ring.receive(from: a.ring)
        check(try await missing.pass(cloud) == .synced, "fresh store reads the live record")
        let lost = try missing.cards()[0]
        missing.context.delete(lost)
        try missing.context.save()
        check(try await missing.pass(cloud) == .conflicts(1) && cloud.writes == before,
              "missing local store cannot trigger an implicit deletion")
        CardCloudSync.stageUserDeletion(source, in: a.context)
        try a.context.save()
        check(try await a.pass(cloud) == .synced && cloud.records[id]?.deleted == true, "signed deletion intent")
        check(try await b.pass(cloud) == .conflicts(1) && copy.name == "Private offline edit",
              "delete versus edit preserves local work")
        let tombstone = cloud.records[id]!.data!
        check(try CardCloudEnvelope.decode(tombstone, record: id, deleted: true, account: a.account,
                                           keys: a.ring) == nil, "verified tombstone")
        reject { _ = try CardCloudEnvelope.decode(tombstone, record: id, deleted: false, account: a.account, keys: a.ring) }
        reject { _ = try CardCloudEnvelope.decode(first, record: id, deleted: true, account: a.account, keys: a.ring) }
        reject { _ = try CardCloudEnvelope.decode(first, record: UUID().uuidString, deleted: false,
                                                  account: a.account, keys: a.ring) }
        // Even the same key material must not allow cross-account delivery.
        try a.ring.add(account: "other", id: firstWriter, key: a.ring.find(account: a.account, id: firstWriter)!)
        reject { _ = try CardCloudEnvelope.decode(first, record: id, deleted: false, account: "other", keys: a.ring) }
        let object = try PropertyListSerialization.propertyList(from: first, format: nil) as! [String: Any]
        for field in ["version", "sealed"] {
            var changed = object
            if field == "version" { changed[field] = 99 }
            else { var data = changed[field] as! Data; data[data.count - 1] ^= 1; changed[field] = data }
            let invalid = try PropertyListSerialization.data(fromPropertyList: changed, format: .binary, options: 0)
            reject { _ = try CardCloudEnvelope.decode(invalid, record: id, deleted: false, account: a.account, keys: a.ring) }
        }
        // A fresh device can read writer one but not writer two. A single
        // unresolved item must defer the entire pull without mutating the store.
        let newcomer = try Device("newcomer", at: folder)
        try newcomer.ring.add(account: a.account, id: firstWriter,
                              key: a.ring.find(account: a.account, id: firstWriter)!)
        let mixed = FixtureServer()
        mixed.records[id] = .init(deleted: false, data: first)
        let secondID = UUID().uuidString
        let secondBody = try CardCloudEnvelope.encode(nil, record: secondID, writer: secondWriter,
                                                       account: b.account, keys: b.ring)
        mixed.records[secondID] = .init(deleted: true, data: secondBody)
        do { _ = try await newcomer.pass(mixed); fatalError("expected a pending key") }
        catch CardCloudEnvelope.Failure.waitingForKey {}
        check(try newcomer.cards().isEmpty && mixed.writes == 0 && newcomer.journal().confirmed.isEmpty,
              "no partial write, pull or acknowledgement while a key is missing")
        newcomer.ring.receive(from: b.ring)
        check(try await newcomer.pass(mixed) == .synced && newcomer.cards().count == 1,
              "delayed second key completes prior pull")
        check(try newcomer.journal().deleted.contains(secondID), "authenticated delete retained")
        let fileCard = try newcomer.cards()[0]
        fileCard.originalImageURL = "synthetic.jpg"
        try newcomer.context.save()
        mixed.records[id] = cloud.records[id]
        check(try await newcomer.pass(mixed) == .conflicts(1) && newcomer.cards().count == 1,
              "an incoming deletion cannot discard a local-only attachment")
        fileCard.originalImageURL = nil
        try newcomer.context.save()
        check(try await newcomer.pass(mixed) == .synced && newcomer.cards().isEmpty && mixed.writes == 0,
              "an unmodified copy accepts an authenticated deletion without uploading")
        mixed.records[id] = .init(deleted: false, data: first)
        check(try await newcomer.pass(mixed) == .conflicts(1) && newcomer.cards().isEmpty,
              "a stale live record cannot undo a confirmed deletion")
        let untouched = try originalStore(legacy)
        let retained = try untouched.mainContext.fetch(FetchDescriptor<CardModel>())
        check(retained.count == 1 && retained[0].id == id && retained[0].name == "Synthetic branch card",
              "deleting the staged card leaves the original library intact")
        check(retained[0].payloadEncrypted == original, "original ciphertext retained")
        check(try retained[0].decryptPayload(masterKey: legacyKey) == code, "original code still readable")
        print("PASS \(count) sealed replica checks using temporary SwiftData stores, simulated keys and network")
    }
}
