#!/usr/bin/env bash
# Compile the production Foundation-only builder, not a duplicate implementation.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
{ printf 'import Foundation\n'; sed -n '/^struct CardOnCueAPIURL {$/,/^}$/p' "$root/CardOnCue/APIClient.swift"; } > "$tmp/CardOnCueAPIURL.swift"
grep -q '^struct CardOnCueAPIURL {$' "$tmp/CardOnCueAPIURL.swift"
swiftc -parse-as-library "$tmp/CardOnCueAPIURL.swift" "$root/scripts/CardAPIURLChecks.swift" -o "$tmp/CardAPIURLChecks"
"$tmp/CardAPIURLChecks"
