import Foundation

@main
enum CardCloudMergeChecks {
    static func main() {
        typealias Action = CardCloudMergeAction
        let cases: [(String, String?, String?, String?, Bool, Action)] = [
            ("unchanged", "a", "a", "a", false, .leave),
            ("matching first sync", "a", "a", nil, false, .leave),
            ("first local", "a", nil, nil, false, .upload),
            ("first remote", nil, "a", nil, false, .download),
            ("independent first edits", "a", "b", nil, false, .conflict),
            ("offline edit", "b", "a", "a", false, .upload),
            ("remote edit", "a", "b", "a", false, .download),
            ("parallel edits", "b", "c", "a", false, .conflict),
            ("local deletion", nil, "a", "a", false, .upload),
            ("remote deletion", "a", nil, "a", true, .download),
            ("already deleted", nil, nil, "a", true, .leave),
            ("no tombstone resurrection", "a", nil, nil, true, .conflict),
            ("remote deletion vs edit", "b", nil, "a", true, .conflict),
            ("local deletion vs edit", nil, "b", "a", false, .conflict),
        ]
        for (name, local, remote, baseline, deleted, expected) in cases {
            precondition(Action.decide(local: local, server: remote, baseline: baseline, serverDeleted: deleted) == expected, name)
        }
        print("PASS: \(cases.count) synthetic CloudKit merge cases")
    }
}
