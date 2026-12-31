import CloudKit
import Combine
import CryptoKit
import Foundation
import SwiftData

/// Included only in the isolated V2 store. The marker and the explicit
/// user deletion commit together. A missing store alone cannot erase a peer.
@Model
final class CardCloudDeletion {
    var cardID: String
    init(cardID: String) { self.cardID = cardID }
}

@MainActor
final class CardCloudSync: ObservableObject {
    // Replication is developer-preview only until signed native account QA and
    // production schema checks pass. Preview never opens the user's real library.
    nonisolated static var isPreviewEnabled: Bool {
        #if DEBUG
        KeychainService.cloudPreview
        #else
        false
        #endif
    }

    static let containerID = "iCloud.com.cardoncue.app"
    private static let sealed = KeychainService.sealedPreview
    private static let storeName = sealed ? "CardOnCue-Sealed-Preview-V2" : "CardOnCue-iCloud-Preview"
    private static let zonePrefix = sealed ? "CardOnCueSealedPreviewV2-" : "CardOnCuePreviewV1-"
    private static let recordType = sealed ? "CardOnCueSealedCardV2" : "CardOnCueCardPreviewV1"
    private static let payloadKey = sealed ? "sealedSnapshotV2" : "cardSnapshotV1"
    private static let tombstoneKey = "isDeleted"
    private static let defaultsKey = sealed ? "CardCloudSync.preview.state.v2" : "CardCloudSync.preview.state.v1"
    private static let maxPayload = 850_000

    enum Activity: Equatable {
        case idle, synced, queued, waiting, waitingForKey, accountChanged, conflicts(Int)
    }

    static let preferenceKey = "CardCue.iCloudSyncEnabled"
    @Published private(set) var activity: Activity = .idle
    private var reconciling = false

    private enum Failure: Error { case accountUnavailable, accountChanged, invalidRecord, unmanagedDeletion }

    static func localContainer() throws -> ModelContainer {
        let schema = if sealed {
            Schema([CardModel.self, CardLocation.self, SavedLocation.self, CardCloudDeletion.self])
        } else {
            Schema([CardModel.self, CardLocation.self, SavedLocation.self])
        }
        let configuration = if isPreviewEnabled {
            ModelConfiguration(storeName, schema: schema, cloudKitDatabase: .none)
        } else {
            ModelConfiguration(schema: schema, cloudKitDatabase: .none)
        }
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    static func stageUserDeletion(_ card: CardModel, in context: ModelContext) {
        if sealed { context.insert(CardCloudDeletion(cardID: card.id)) }
        context.delete(card)
    }

    func whileActive(_ store: ModelContainer) async {
        guard Self.isPreviewEnabled, !Task.isCancelled else { return }
        let cloud = CKContainer(identifier: Self.containerID)
        var nextPause = Duration.seconds(8)
        while !Task.isCancelled {
            do {
                guard !reconciling else {
                    try await Task.sleep(for: .seconds(8))
                    continue
                }
                reconciling = true
                defer { reconciling = false }
                let result = try await reconcile(store, cloud: cloud)
                guard !Task.isCancelled else { return }
                activity = result
                nextPause = .seconds(8)
            } catch is KeychainService.KeychainError, CardCloudEnvelope.Failure.waitingForKey {
                guard !Task.isCancelled else { return }
                activity = .waitingForKey
                nextPause = .seconds(20)
            } catch Failure.accountChanged, CardCloudJournal.Failure.accountChanged {
                guard !Task.isCancelled else { return }
                activity = .accountChanged
                nextPause = .seconds(30)
            } catch {
                guard !Task.isCancelled else { return }
                activity = .waiting
                if let duration = (error as? CKError)?.retryAfterSeconds, duration.isFinite,
                   duration > 8, duration < 3600 {
                    nextPause = .seconds(duration)
                } else {
                    nextPause = .seconds(20)
                }
            }
            do { try await Task.sleep(for: nextPause) } catch { return }
        }
    }

    private func currentAccount(_ cloud: CKContainer) async throws -> String {
        try Task.checkCancellation()
        guard try await cloud.accountStatus() == .available else { throw Failure.accountUnavailable }
        let id = try await cloud.userRecordID().recordName
        try Task.checkCancellation()
        guard !id.isEmpty else { throw Failure.accountUnavailable }
        return Self.hex(SHA256.hash(data: Data(id.utf8)))
    }

    private func verify(_ account: String, on cloud: CKContainer) async throws {
        guard try await currentAccount(cloud) == account else { throw Failure.accountChanged }
    }

    private func reconcile(_ store: ModelContainer, cloud: CKContainer) async throws -> Activity {
        let account = try await currentAccount(cloud)
        let binding = try UserDefaults.standard.data(forKey: Self.defaultsKey).map {
            try JSONDecoder().decode(CardCloudJournal.Binding.self, from: $0)
        }
        guard binding == nil || binding?.account == account else { throw Failure.accountChanged }

        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true)
        let url = directory.appendingPathComponent(Self.storeName + ".journal")
        let keychain = KeychainService()
        let key: SymmetricKey
        if let existing = try keychain.getMasterKey() {
            key = existing
        } else {
            guard binding == nil, !FileManager.default.fileExists(atPath: url.path) else {
                throw KeychainService.KeychainError.itemNotFound
            }
            key = try keychain.keyForSavingCard(in: store.mainContext)
        }
        let state = try CardCloudJournal.open(at: url, account: account, key: key, binding: binding)
        if binding?.journalRequired != true {
            try state.save(at: url, key: key)
            let marker = CardCloudJournal.Binding(account: account, journalRequired: true)
            UserDefaults.standard.set(try JSONEncoder().encode(marker), forKey: Self.defaultsKey)
        }

        let database = cloud.privateCloudDatabase
        let zone = CKRecordZone(zoneName: Self.zonePrefix + account.prefix(24))
        let zoneResult = try await database.recordZones(for: [zone.zoneID])[zone.zoneID]
        switch zoneResult {
        case .success: break
        case .failure(let error):
            guard (error as? CKError)?.code == .zoneNotFound, state.confirmed.isEmpty, state.pending.isEmpty else { throw error }
            try await verify(account, on: cloud)
            _ = try await database.save(zone)
        case nil: throw Failure.invalidRecord
        }

        var records: [String: CKRecord] = [:]
        var token: CKServerChangeToken?
        repeat {
            try Task.checkCancellation()
            let batch = try await database.recordZoneChanges(inZoneWith: zone.zoneID, since: token)
            for (id, change) in batch.modificationResultsByID {
                let record = try change.get().record
                guard record.recordType == Self.recordType, UUID(uuidString: id.recordName) != nil else {
                    throw Failure.invalidRecord
                }
                records[id.recordName] = record
            }
            // Our deletes use tombstones. Do not silently recreate an out-of-band removal.
            guard batch.deletions.isEmpty else { throw Failure.unmanagedDeletion }
            token = batch.moreComing ? batch.changeToken : nil
        } while token != nil

        let incoming = try records.mapValues { record -> WireRecord in
            guard let flag = record[Self.tombstoneKey] as? NSNumber, flag == 0 || flag == 1 else {
                throw Failure.invalidRecord
            }
            return WireRecord(deleted: flag.boolValue, data: record.encryptedValues[Self.payloadKey] as? Data)
        }
        let keys: CardCloudKeyStore?
        #if DEBUG
        keys = Self.sealed ? PreviewCloudKeys() : nil
        #else
        keys = nil
        #endif
        guard Self.sealed == (keys != nil) else { throw Failure.invalidRecord }
        return try await apply(incoming, store: store, journal: state, at: url, key: key, keys: keys,
                               verify: { try await self.verify(account, on: cloud) }) { id, wire in
            let cloudID = CKRecord.ID(recordName: id, zoneID: zone.zoneID)
            let record = records[id] ?? CKRecord(recordType: Self.recordType, recordID: cloudID)
            record[Self.tombstoneKey] = NSNumber(value: wire.deleted)
            record.encryptedValues[Self.payloadKey] = wire.data as NSData?
            try Task.checkCancellation()
            let outcome = try await database.modifyRecords(saving: [record], deleting: [],
                                                           savePolicy: .ifServerRecordUnchanged)
            guard let result = outcome.saveResults[cloudID] else { throw Failure.invalidRecord }
            do { _ = try result.get() } catch let error as CKError where error.code == .serverRecordChanged {
                return false
            }
            return true
        }
    }

    struct WireRecord {
        let deleted: Bool
        let data: Data?
    }

    /// Reconcile the complete record set. The transport owns account checks
    /// and conditional saves. Host tests exercise this same code without CKContainer.
    func apply(_ records: [String: WireRecord], store: ModelContainer, journal: CardCloudJournal,
               at url: URL, key: SymmetricKey, keys: CardCloudKeyStore?,
               verify: () async throws -> Void,
               upload: (String, WireRecord) async throws -> Bool) async throws -> Activity {
        var state = journal
        let account = state.account
        try await verify()
        // Apply through the visible context so its Queries see the pull.
        // Defer if an editor has an uncommitted local change.
        let context = store.mainContext
        guard !context.hasChanges else { return .queued }
        var localCards: [String: CardModel] = [:]
        for card in try context.fetch(FetchDescriptor<CardModel>()) {
            guard UUID(uuidString: card.id) != nil, localCards[card.id] == nil else {
                throw Failure.invalidRecord
            }
            localCards[card.id] = card
        }

        // Abort if known records disappeared from a reset zone. Local data stays intact.
        guard state.confirmed.isSubset(of: Set(records.keys)) else {
            throw Failure.unmanagedDeletion
        }

        var conflicts = 0
        let ids = Set(localCards.keys).union(records.keys).union(state.pending.keys).sorted()
        let deletions = keys == nil ? Set<String>() : Set(try context.fetch(FetchDescriptor<CardCloudDeletion>()).map(\.cardID))
        // Validate every envelope before the first local mutation. A missing
        // writer key cannot turn a partial pull into a series of local updates.
        var snapshots: [String: CardCloudSnapshot] = [:]
        for (id, record) in records {
            guard UUID(uuidString: id) != nil else { throw Failure.invalidRecord }
            let serverDeleted = record.deleted
            let wire = record.data
            guard (wire?.count ?? 0) <= Self.maxPayload else { throw Failure.invalidRecord }
            let remoteData: Data?
            if let keys {
                guard let wire else { throw Failure.invalidRecord }
                remoteData = try CardCloudEnvelope.decode(wire, record: id, deleted: serverDeleted,
                                                         account: account, keys: keys)
            } else {
                guard serverDeleted == (wire == nil) else { throw Failure.invalidRecord }
                remoteData = wire
            }
            snapshots[id] = try remoteData.map { try CardCloudSnapshot.received($0, id: id) }
        }
        var writes: [(id: String, payload: Data?, fingerprint: String?)] = []
        for id in ids {
            let serverDeleted = records[id]?.deleted ?? false
            let remoteData = keys == nil ? records[id]?.data : nil
            let snapshot = snapshots[id]
            let remote = try snapshot?.encoded()
            let card = localCards[id]
            let localData: Data?
            do {
                localData = try card.map { try CardCloudSnapshot($0, key: key).encoded() }
            } catch {
                conflicts += 1
                continue
            }
            let localHash = localData.map { Self.fingerprint($0, key: key) }
            let serverHash = remote.map { Self.fingerprint($0, key: key) }

            // Normalize a previously confirmed V1 payload only when the exact
            // server bytes still match this device's old confirmation.
            if let remoteData, remoteData != remote,
               state.baseline[id] == Self.fingerprint(remoteData, key: key), let serverHash {
                state.confirm(id, fingerprint: serverHash)
            }
            let decision = try state.decide(id, local: localHash, remote: serverHash, tombstone: serverDeleted)
            if keys != nil {
                // Deleting an unconfirmed card cannot remove a different writer's
                // first record. Never recreate a locally deleted identity either.
                let missingIntent = decision == .upload && card == nil && !deletions.contains(id)
                let wouldRestore = deletions.contains(id) && (card != nil || (decision == .download && !serverDeleted))
                if missingIntent || wouldRestore {
                    conflicts += 1
                    continue
                }
            }
            switch decision {
            case .leave:
                state.settle(id, remote: serverHash, tombstone: serverDeleted)
            case .conflict:
                conflicts += 1
            case .upload:
                guard (localData?.count ?? 0) <= Self.maxPayload else {
                    conflicts += 1
                    continue
                }
                writes.append((id, localData, localHash))
            case .download:
                do {
                    if let snapshot {
                        // A locally retained custom icon cannot round-trip a
                        // different scalar icon. Keep both versions for review.
                        if let card, let icon = card.getIcon(), icon.type == .image || icon.type == .drawing,
                           snapshot.iconData != nil || snapshot.iconName != card.iconName {
                            conflicts += 1
                            continue
                        }
                        let target = card ?? CardModel(id: id, userId: "", name: "", barcodeType: .qr,
                                                       payloadEncrypted: Data())
                        if card == nil { context.insert(target) }
                        try snapshot.apply(to: target, localKey: key, context: context)
                    } else if let card {
                        // Preview has no real library; retain file-backed records pending attachment support.
                        if [card.originalImageURL, card.processedImageURL, card.croppedBarcodeImageURL,
                            card.drawingDataURL].contains(where: { $0 != nil }) ||
                            card.getIcon()?.type == .image || card.getIcon()?.type == .drawing {
                            conflicts += 1
                            continue
                        }
                        context.delete(card)
                    }
                    try context.save()
                } catch {
                    context.rollback()
                    throw error
                }
                state.settle(id, remote: serverHash, tombstone: serverDeleted)
            }
        }
        if state != journal { try state.save(at: url, key: key) }
        var deferred = false
        let expected = writes.isEmpty ? [:] : try localFingerprints(context, key: key)
        for write in writes {
            try await verify()
            // Re-check a queued save against the latest local snapshot after awaits.
            let latestContext = store.mainContext
            guard !latestContext.hasChanges else { return .queued }
            let id = write.id
            let latest = try latestContext.fetch(FetchDescriptor<CardModel>()).first { $0.id == id }
            let hash = try latest.map { Self.fingerprint(try CardCloudSnapshot($0, key: key).encoded(), key: key) }
            guard hash == write.fingerprint else { deferred = true; continue }
            let wire: Data?
            if let keys {
                let needsWriter = state.writerID == nil
                let writer = try state.writer(using: keys)
                // Persist the unique writer before a lookup that may be delayed.
                if needsWriter { try state.save(at: url, key: key) }
                wire = try CardCloudEnvelope.encode(write.payload, record: id, writer: writer, account: account, keys: keys)
            } else {
                wire = write.payload
            }
            guard (wire?.count ?? 0) <= Self.maxPayload else { conflicts += 1; continue }
            state.enqueue(id, fingerprint: write.fingerprint)
            try state.save(at: url, key: key)
            activity = .queued

            try Task.checkCancellation()
            let accepted = try await upload(id, WireRecord(deleted: write.payload == nil, data: wire))
            try await verify()
            guard accepted else {
                conflicts += 1
                continue
            }
            state.confirm(id, fingerprint: write.fingerprint)
            try state.save(at: url, key: key)
        }
        if conflicts > 0 { return .conflicts(conflicts) }
        guard !deferred, state.pending.isEmpty, !context.hasChanges,
              try (writes.isEmpty || localFingerprints(context, key: key) == expected) else { return .queued }
        return .synced
    }

    private func localFingerprints(_ context: ModelContext, key: SymmetricKey) throws -> [String: String] {
        var result: [String: String] = [:]
        for card in try context.fetch(FetchDescriptor<CardModel>()) {
            guard result[card.id] == nil else { throw Failure.invalidRecord }
            result[card.id] = Self.fingerprint(try CardCloudSnapshot(card, key: key).encoded(), key: key)
        }
        return result
    }

    private static func fingerprint(_ data: Data, key: SymmetricKey) -> String {
        hex(HMAC<SHA256>.authenticationCode(for: data, using: key))
    }

    private static func hex(_ bytes: some Sequence<UInt8>) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }
}
