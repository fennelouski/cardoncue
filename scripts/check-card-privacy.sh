#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
# Reject reintroduction of implicit submission from private pin or card flows.
python3 - <<'PY'
from pathlib import Path
import re
files = list(Path('CardOnCue').rglob('*.swift'))
for file in files:
    text = file.read_text()
    assert not re.search(r'\b(reportCardLocation|ensureServerCardId|syncCard|CardServerSync)\b', text), file
    if file.name != 'APIClient.swift':
        assert not re.search(r'\.(createCard|matchCardTemplate|discoverGiftCardBrand|resolveBrand)\s*\(', text), file
    if file.name in ['AddLocationsOnMapView.swift', 'CardDetailView.swift', 'SharedCardReviewView.swift']:
        assert 'apiClient' not in text and 'URLSession' not in text, file
assert 'AppUser.id' not in Path('CardOnCue/CardUsageFooterView.swift').read_text()
print('PASS private pin and card submission source checks')
PY
xcrun swiftc CardOnCue/{APIClient,BarcodeType,Card,KeychainService}.swift scripts/CardPrivacyChecks.swift -o "$scratch/check"
"$scratch/check"
