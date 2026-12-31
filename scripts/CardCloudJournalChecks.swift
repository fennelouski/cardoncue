import CryptoKit
import Foundation

@main struct JournalChecks {
    static func main() throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        let url = folder.appendingPathComponent("journal")
        let key = SymmetricKey(data: Data(repeating: 43, count: 32))
        let account = "fixture-account-A"
        let binding = CardCloudJournal.Binding(account: account, journalRequired: true)
        let id = "fixture-first-card"
        typealias Journal = CardCloudJournal
        func check(_ ok: @autoclosure () throws -> Bool, _ label: String) throws {
            if try !ok() { fatalError(label) }
        }
        func reject(_ f: () throws -> Void) {
            do { try f(); fatalError("expected rejection") } catch {}
        }
        func read() throws -> Journal { try Journal.open(at: url, account: account, key: key, binding: binding) }
        switch CommandLine.arguments[1] {
        case "stage":
            reject { _ = try read() }
            let legacy = Data(#"{"account":"fixture-account-A","baseline":{"prior":"v0"}}"#.utf8)
            let prior = try JSONDecoder().decode(Journal.Binding.self, from: legacy)
            var state = try Journal.open(at: url, account: account, key: key, binding: prior)
            try check(state.baseline["prior"] == "v0", "legacy confirmed state retained")
            state.enqueue(id, fingerprint: "fixture-hash-v1")
            state.enqueue("prior", fingerprint: nil)
            try state.save(at: url, key: key)
            let data = try Data(contentsOf: url)
            for field in [account, id, "fixture-hash-v1"] {
                try check(data.range(of: Data(field.utf8)) == nil, "encrypted sidecar")
            }
        case "recover":
            var state = try read()
            try check(state.pending.count == 2, "intent survives process exit")
            try check(state.decide(id, local: nil, remote: "other", tombstone: false) == .conflict,
                      "no resurrection on unacknowledged first upload vs independent edit")
            try check(state.decide(id, local: "v2", remote: nil, tombstone: false) == .upload,
                      "unsent changes retry using latest local card")
            try check(state.decide(id, local: nil, remote: "fixture-hash-v1", tombstone: false) == .upload,
                      "new local deletion after successful first upload")
            try check(state.pending[id] == nil && state.baseline[id] == "fixture-hash-v1", "recover committed edit")
            try check(state.decide("prior", local: nil, remote: "v0", tombstone: false) == .upload, "retry delete")
            try check(state.decide("prior", local: nil, remote: "v1", tombstone: false) == .conflict,
                      "do not delete a conflicting update")
            try check(state.decide("prior", local: "new", remote: nil, tombstone: true) == .conflict,
                      "no resurrection after interrupted delete")
            try check(state.pending.isEmpty && state.deleted.contains("prior"), "confirm server tombstone")
            try state.save(at: url, key: key)
        case "verify":
            var state = try read()
            try check(state.confirmed == [id, "prior"], "live and deleted identities survive relaunch")
            try check(state.decide("prior", local: nil, remote: "old", tombstone: false) == .conflict,
                      "reject remote resurrection")
            reject { _ = try state.decide("prior", local: nil, remote: nil, tombstone: false) }
            reject { _ = try state.decide(id, local: "unchanged", remote: nil, tombstone: false) }
            reject { _ = try state.decide(id, local: nil, remote: "invalid", tombstone: true) }
            reject { _ = try Journal.open(at: url, account: "fixture-B", key: key, binding: binding) }
            reject { _ = try Journal.open(at: url, account: "fixture-B", key: key, binding: nil) }
            reject { _ = try Journal.open(at: url, account: account, key: .init(size: .bits256), binding: binding) }
            var damaged = try Data(contentsOf: url)
            damaged[damaged.count - 1] ^= 1
            try damaged.write(to: url, options: .atomic)
            reject { _ = try read() }
        default: fatalError("unknown phase")
        }
        print("PASS journal " + CommandLine.arguments[1])
    }
}
