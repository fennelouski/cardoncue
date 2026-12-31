import CryptoKit
import Foundation

/// The SwiftData library holds the latest encrypted local card. This sidecar
/// records the exact write that may have reached CloudKit before interruption.
/// Never replay an older card body over the current local edit.
struct CardCloudJournal: Codable, Equatable {
    enum Failure: Error { case accountChanged, invalidJournal, unmanagedDeletion }
    struct Intent: Codable, Equatable {
        let fingerprint: String? // nil is a deletion, distinct from no intent
    }

    private var schema = 1
    private(set) var account: String
    private(set) var baseline: [String: String]
    private(set) var writerID: UUID?
    private(set) var deleted: Set<String> = []
    private(set) var pending: [String: Intent] = [:]

    /// V1 preview defaults also decode as a binding. Once migrated, the
    /// independent marker prevents an absent journal from becoming an empty one.
    struct Binding: Codable {
        let account: String
        var baseline: [String: String] = [:]
        var journalRequired: Bool?
    }

    static func open(at url: URL, account: String, key: SymmetricKey, binding: Binding?) throws -> Self {
        guard !account.isEmpty, binding == nil || binding?.account == account else { throw Failure.accountChanged }
        guard FileManager.default.fileExists(atPath: url.path) else {
            guard binding?.journalRequired != true else { throw Failure.invalidJournal }
            return Self(account: account, baseline: binding?.baseline ?? [:])
        }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: url))
        let data = try AES.GCM.open(box, using: key, authenticating: context(account))
        let journal = try JSONDecoder().decode(Self.self, from: data)
        guard journal.schema == 1, journal.account == account,
              journal.deleted.isDisjoint(with: journal.baseline.keys) else { throw Failure.invalidJournal }
        return journal
    }

    func save(at url: URL, key: SymmetricKey) throws {
        let sealed = try AES.GCM.seal(JSONEncoder().encode(self), using: key, authenticating: Self.context(account))
        guard let bytes = sealed.combined else { throw Failure.invalidJournal }
        try bytes.write(to: url, options: .atomic)
    }

    private static func context(_ account: String) -> Data {
        Data("CardOnCue.preview.journal.v1/\(account)".utf8)
    }

    mutating func writer(using keys: CardCloudKeyStore) throws -> UUID {
        if let writerID { return writerID }
        let id = UUID()
        try keys.add(account: account, id: id, key: SymmetricKey(size: .bits256))
        writerID = id
        return id
    }

    var confirmed: Set<String> { Set(baseline.keys).union(deleted) }

    mutating func enqueue(_ id: String, fingerprint: String?) {
        pending[id] = Intent(fingerprint: fingerprint)
    }

    mutating func confirm(_ id: String, fingerprint: String?) {
        pending[id] = nil
        baseline[id] = fingerprint
        if fingerprint == nil { deleted.insert(id) } else { deleted.remove(id) }
    }

    /// Recover an acknowledgement lost between remote commit and local save.
    /// A different first write after a local deletion must remain a conflict.
    mutating func decide(_ id: String, local: String?, remote: String?, tombstone: Bool) throws -> CardCloudMergeAction {
        guard !(tombstone && remote != nil) else { throw Failure.invalidJournal }
        let present = remote != nil || tombstone
        guard present || (baseline[id] == nil && !deleted.contains(id)) else { throw Failure.unmanagedDeletion }
        if let attempted = pending[id] {
            if present && attempted.fingerprint == remote {
                confirm(id, fingerprint: remote)
            } else if remote != baseline[id] && remote != local {
                return .conflict
            }
        }
        // Never infer restoration from a live record reusing a deleted identity.
        if deleted.contains(id) && !tombstone { return .conflict }
        return CardCloudMergeAction.decide(local: local, server: remote, baseline: baseline[id], serverDeleted: tombstone)
    }

    mutating func settle(_ id: String, remote: String?, tombstone: Bool) {
        if remote != nil || tombstone { confirm(id, fingerprint: remote) }
        else { pending[id] = nil } // abandoned, never-committed local creation
    }
}
