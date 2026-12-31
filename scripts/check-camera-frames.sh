#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
xcrun swiftc CardOnCue/{BarcodeType,CameraFrameSelection}.swift scripts/CameraFrameChecks.swift -o "$scratch/frame"
"$scratch/frame"
