import Foundation

enum CardCloudMergeAction: Equatable {
    case leave, upload, download, conflict

    /// Only publish a deletion when this device previously confirmed that record.
    /// Independent edits are not silently resolved by clock time.
    static func decide<T: Equatable>(local: T?, server: T?, baseline: T?) -> Self {
        if local == server { return .leave }
        if local == baseline { return .download }
        if server == baseline { return .upload }
        return .conflict
    }

    /// A confirmed server tombstone must not be turned back into a card implicitly.
    static func decide<T: Equatable>(
        local: T?, server: T?, baseline: T?, serverDeleted: Bool
    ) -> Self {
        if serverDeleted && local != nil && baseline == nil { return .conflict }
        return decide(local: local, server: server, baseline: baseline)
    }
}
