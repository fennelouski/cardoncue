#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
files=(CardCloudSync/*.swift CardOnCue/{CardModel,CardProcessingMetadata,BarcodeType,CardIcon,OCRData,SavedLocation,KeychainService}.swift scripts/CardReplicaChecks.swift)
for mode in debug release; do
    flags=()
    if [[ "$mode" == debug ]]; then flags=(-D DEBUG); fi
    xcrun swiftc -j 1 -whole-module-optimization -parse-as-library -swift-version 5 \
      -module-cache-path "$scratch/modules" ${flags[@]+"${flags[@]}"} "${files[@]}" -o "$scratch/$mode"
    "$scratch/$mode" --gate-only
    "$scratch/$mode" --gate-only --cardoncue-icloud-preview
    "$scratch/$mode" --gate-only --cardoncue-sealed-preview
done
"$scratch/debug" "$scratch" --seed-legacy
"$scratch/debug" "$scratch" --cardoncue-sealed-preview
