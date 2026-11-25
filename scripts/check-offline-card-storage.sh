#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
xcrun swiftc -swift-version 5 -parse-as-library -module-cache-path "$work/modules" \
  CardOnCue/{CardModel,CardProcessingMetadata,BarcodeType,CardIcon,OCRData,SavedLocation,CardCopyField,SharedCardInbox,BranchPresentationSession}.swift \
  CardOnCueCompanion/CompanionCardDraft.swift scripts/CardOfflineChecks.swift -o "$work/check"
for phase in write edit read; do "$work/check" "$phase" "$work"; done
