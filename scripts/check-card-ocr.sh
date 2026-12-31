#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
# Only the OCR result's value type is needed on the host. Do not run a model,
# read an image or request permissions to test printed text parsing.
{
  echo 'import Foundation'
  echo 'enum VisionOCRService {'
  sed -n '/^    struct OCRResult {/,/^    }$/p' CardOnCue/VisionOCRService.swift
  echo '}'
} > "$scratch/Result.swift"
if grep -En 'MKLocalSearch|CLGeocoder|GeofenceManager|URLSession|APIClient|includeLocationSuggestions|suggestedLocations' \
    CardOnCue/{CardDataParser,OCRSegmentDetector,RapidSaveService}.swift; then
    echo "Unexpected location or network dependency in OCR pipeline" >&2
    exit 1
fi
xcrun swiftc -j 1 -parse-as-library "$scratch/Result.swift" CardOnCue/{CardDataParser,OCRSegmentDetector,OCRData,RapidSaveService}.swift \
  scripts/CardOCRChecks.swift -o "$scratch/check"
"$scratch/check"
