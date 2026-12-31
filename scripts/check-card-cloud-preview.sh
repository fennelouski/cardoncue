#!/bin/bash
# Host-side core checks only; a signed test-device run still gates sync claims.
set -euo pipefail
cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
xcrun swiftc CardCloudSync/CardCloudMerge.swift scripts/CardCloudMergeChecks.swift -o "$scratch/merge"
"$scratch/merge"

xcrun swiftc CardCloudSync/{CardCloudMerge,CardCloudJournal,CardCloudEnvelope}.swift scripts/CardCloudJournalChecks.swift -o "$scratch/journal-check"
for phase in stage recover verify; do "$scratch/journal-check" "$phase" "$scratch"; done

# Preserve actual CardModel properties and methods, replacing only SwiftData
# storage/macros for hosts that cannot invoke the Xcode Swift plugin server.
sed -e '/^import SwiftData$/d' -e '/^@Model$/d' -e '/^ * @Relationship/d' CardOnCue/CardModel.swift > "$scratch/Model.swift"
sed -e '/^import SwiftData$/d' -e '/^@Model$/d' CardOnCue/SavedLocation.swift > "$scratch/SavedLocation.swift"
sed -e '/^import SwiftData$/d' -e '/^@Model$/d' CardCloudSync/CardCloudSync.swift > "$scratch/Sync.swift"
sed '/^import SwiftData$/d' CardCloudSync/CardLibraryKey.swift > "$scratch/LibraryKey.swift"
sed '/^import SwiftData$/d' CardCloudSync/CardCloudSnapshot.swift > "$scratch/Snapshot.swift"
cat > "$scratch/Stubs.swift" <<'SWIFT'
import Foundation
struct Schema { init(_ types: [Any.Type]) {} }
struct ModelConfiguration { enum Database { case none }; init(_ name: String? = nil, schema: Schema, cloudKitDatabase: Database) {} }
class ModelContainer { var mainContext = ModelContext(); init(for schema: Schema, configurations: [ModelConfiguration]) throws {} }
struct FetchDescriptor<M> { var fetchLimit = 0; init() {} }
class ModelContext {
    var hasChanges = false
    func fetch<M>(_ descriptor: FetchDescriptor<M>) throws -> [M] { [] }
    func insert<M>(_ model: M) {}
    func delete<M>(_ model: M) {}
    func save() throws {}
    func rollback() {}
}
SWIFT
xcrun swiftc -D DEBUG "$scratch"/*.swift CardCloudSync/{CardCloudMerge,CardCloudJournal,CardCloudEnvelope}.swift \
    CardOnCue/{KeychainService,CardIcon,BarcodeType,OCRData,CardProcessingMetadata}.swift \
    scripts/CardCloudSnapshotChecks.swift -o "$scratch/snapshot"
"$scratch/snapshot"
