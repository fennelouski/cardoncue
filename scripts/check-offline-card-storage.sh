#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library -module-cache-path "$work/modules" \
  CardOnCue/{CardModel,CardProcessingMetadata,BarcodeType,CardIcon,OCRData,SavedLocation,CardCopyField,SharedCardInbox,SharedCardImport,KeychainService,WatchCardSnapshot,BranchPresentationSession}.swift \
  CardOnCueCompanion/CompanionCardDraft.swift CardCloudSync/{CardCloudSnapshot,CardLibraryKey,CardCloudEnvelope,CardCloudJournal,CardCloudMerge}.swift scripts/CardOfflineChecks.swift -o "$work/check"
for phase in write edit read migrate verifyMigration stageShare commitShare retryShare; do "$work/check" "$phase" "$work"; done
