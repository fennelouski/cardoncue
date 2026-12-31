import CloudKit
import Combine
import CryptoKit
import Foundation
import SwiftData

@MainActor
final class CardCloudSync: ObservableObject {
    // Replication is developer-preview only until signed native account QA and
    // production schema checks pass. Preview never opens the user's real library.
    nonisolated static var isPreviewEnabled: Bool {
        #if DEBUG
        !KeychainService.usesTemporaryLibrary && ProcessInfo.processInfo.arguments.contains("--cardoncue-icloud-preview")
        #else
        false
        #endif
    }

    static let containerID = "iCloud.com.cardoncue.app"
    private static let recordType = "CardOnCueCardPreviewV1"
    private static let payloadKey = "cardSnapshotV1"
    private static let tombstoneKey = "isDeleted"
    private static let defaultsKey = "CardCloudSync.preview.state.v1"
    private static let maxPayload = 850_000

    enum Activity: Equatable {
        case idle, synced, waiting, accountChanged, conflicts(Int)
    }

    static let preferenceKey = "CardCue.iCloudSyncEnabled"
    @Published private(set) var activity: Activity = .idle
    private var reconciling = false

    struct State: Codable {
        var account: String
        var baseline: [String: String] = [:]
    }

    private enum Failure: Error { case accountUnavailable, accountChanged, invalidRecord, unmanagedDeletion }

    static func localContainer() throws -> ModelContainer {
        let schema = Schema([CardModel.self, CardLocation.self, SavedLocation.self])
        let configuration = if isPreviewEnabled {
            ModelConfiguration("CardOnCue-iCloud-Preview", schema: schema, cloudKitDatabase: .none)
        } else {
            ModelConfiguration(schema: schema, cloudKitDatabase: .none)
        }
        return try ModelContainer(for: schema, configurations: [configuration])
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
                let conflicts = try await reconcile(store, cloud: cloud)
                guard !Task.isCancelled else { return }
                activity = conflicts == 0 ? .synced : .conflicts(conflicts)
                nextPause = .seconds(8)
            } catch Failure.accountChanged {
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

    private func reconcile(_ store: ModelContainer, cloud: CKContainer) async throws -> Int {
        let account = try await currentAccount(cloud)
        var state: State
        if let saved = UserDefaults.standard.data(forKey: Self.defaultsKey) {
            state = try JSONDecoder().decode(State.self, from: saved)
            guard state.account == account else { throw Failure.accountChanged }
        } else {
            state = State(account: account)
            try persist(state)
        }

        let database = cloud.privateCloudDatabase
        let zone = CKRecordZone(zoneName: "CardOnCuePreviewV1-\(account.prefix(24))")
        let zoneResult = try await database.recordZones(for: [zone.zoneID])[zone.zoneID]
        switch zoneResult {
        case .success: break
        case .failure(let error):
            guard (error as? CKError)?.code == .zoneNotFound, state.baseline.isEmpty else { throw error }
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
        try await verify(account, on: cloud)

        // Apply through the visible context so its Queries see the pull.
        // Defer if an editor has an uncommitted local change.
        let context = store.mainContext
        guard !context.hasChanges else { return 1 }
        let keychain = KeychainService()
        var localCards: [String: CardModel] = [:]
        for card in try context.fetch(FetchDescriptor<CardModel>()) {
            guard UUID(uuidString: card.id) != nil, localCards[card.id] == nil else {
                throw Failure.invalidRecord
            }
            localCards[card.id] = card
        }

        let key: SymmetricKey
        if let existing = try keychain.getMasterKey() {
            key = existing
        } else {
            guard localCards.isEmpty, state.baseline.isEmpty else {
                throw KeychainService.KeychainError.itemNotFound
            }
            // A newly enrolled device can rewrap incoming snapshots, but this
            // device never recreates a key for its already-encrypted library.
            key = try keychain.generateAndStoreMasterKey()
        }

        // Abort if known records disappeared from a reset zone. Local data stays intact.
        guard Set(state.baseline.keys).isSubset(of: Set(records.keys)) else {
            throw Failure.unmanagedDeletion
        }

        var conflicts = 0
        let ids = Set(localCards.keys).union(records.keys).sorted()
        // Phase 1 computes changes. It saves individual pulls before any await.
        var writes: [(id: String, payload: Data?, fingerprint: String?)] = []
        for id in ids {
            let record = records[id]
            let serverDeleted = (record?[Self.tombstoneKey] as? NSNumber)?.boolValue == true
            let remoteData = record?.encryptedValues[Self.payloadKey] as? Data
            if record != nil, !serverDeleted, remoteData == nil { throw Failure.invalidRecord }
            let remote = serverDeleted ? nil : remoteData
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

            switch CardCloudMergeAction.decide(local: localHash, server: serverHash,
                                            baseline: state.baseline[id], serverDeleted: serverDeleted) {
            case .leave:
                state.baseline[id] = serverHash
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
                    if let remote {
                        let snapshot = try JSONDecoder().decode(CardCloudSnapshot.self, from: remote)
                        guard snapshot.id == id else { throw Failure.invalidRecord }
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
                state.baseline[id] = serverHash
            }
        }
        try persist(state)

        for write in writes {
            try await verify(account, on: cloud)
            // Re-check a queued save against the latest local snapshot after awaits.
            let latestContext = store.mainContext
            guard !latestContext.hasChanges else { continue }
            let id = write.id
            let latest = try latestContext.fetch(FetchDescriptor<CardModel>()).first { $0.id == id }
            let hash = try latest.map { Self.fingerprint(try CardCloudSnapshot($0, key: key).encoded(), key: key) }
            guard hash == write.fingerprint else { continue }

            let cloudID = CKRecord.ID(recordName: id, zoneID: zone.zoneID)
            let record = records[id] ?? CKRecord(recordType: Self.recordType, recordID: cloudID)
            record[Self.tombstoneKey] = NSNumber(value: write.payload == nil)
            record.encryptedValues[Self.payloadKey] = write.payload as NSData?
            try Task.checkCancellation()
            let outcome = try await database.modifyRecords(saving: [record], deleting: [],
                                                           savePolicy: .ifServerRecordUnchanged)
            guard let result = outcome.saveResults[cloudID] else { throw Failure.invalidRecord }
            do { _ = try result.get() } catch let error as CKError where error.code == .serverRecordChanged {
                conflicts += 1
                continue
            }
            state.baseline[id] = write.fingerprint
            try persist(state)
        }
        return conflicts
    }

    private func persist(_ state: State) throws {
        UserDefaults.standard.set(try JSONEncoder().encode(state), forKey: Self.defaultsKey)
    }

    private static func fingerprint(_ data: Data, key: SymmetricKey) -> String {
        hex(HMAC<SHA256>.authenticationCode(for: data, using: key))
    }

    private static func hex(_ bytes: some Sequence<UInt8>) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }
}
