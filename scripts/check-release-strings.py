#!/usr/bin/env python3
"""Compare the checked-in inventory against the release Swift compiler and explicit lookups."""
import argparse
import json
from pathlib import Path
import re
import runpy
import subprocess
import tempfile
from localization_audit import ROOT, read, table

sdk_checks = runpy.run_path(str(ROOT / "scripts/check-card-sdks.py"))
NAMED = re.compile(r'NSLocalizedString\(\s*"([^"]+)"(?:,\s*value:\s*"([^"]*)")?')
DYNAMIC = {"CardUsageFooterView": ["scan_feedback_yes", "scan_feedback_no"]}


def verify(cache, watch_modules):
    inventory = read(ROOT / "Localization/release-keys.json")
    english = table(ROOT / "CardOnCue/en.lproj/Localizable.strings")
    for name, files in sdk_checks["sources"]().items():
        sdk, os = sdk_checks["TARGETS"][name]
        with tempfile.TemporaryDirectory() as output:
            path = subprocess.check_output(["xcrun", "--sdk", sdk, "--show-sdk-path"], text=True).strip()
            command = ["nice", "-n", "15", "xcrun", "swiftc", "-emit-irgen", "-o", "/dev/null",
                       "-whole-module-optimization", "-j", "1", "-module-cache-path", str(cache / ("cache-" + sdk)),
                       "-swift-version", "5", "-parse-as-library", "-module-name", "CardOnCue",
                       "-target", "arm64-apple-" + os, "-sdk", path,
                       "-emit-localized-strings", "-emit-localized-strings-path", output]
            if sdk == "watchos":
                command += ["-I", str(watch_modules)]
            subprocess.run(command + list(files), check=True, cwd=ROOT)
            expected = set(inventory[name])
            found = {entry["key"] for f in Path(output).glob("*.stringsdata")
                     for entry in json.loads(f.read_text())["tables"].get("Localizable", []) if entry["key"]}
            for file in files:
                for key, default in NAMED.findall(file.read_text()):
                    if default and english.get(key) != default:
                        raise SystemExit(f"{file.name} English default changed for {key}")
                    found.add(key)
                found.update(DYNAMIC.get(file.stem, []))
            if found != expected:
                raise SystemExit(f"{name} missing {sorted(found-expected)}, stale {sorted(expected-found)}")
            print(f"PASS {name} · Swift release extraction and explicit lookups match {len(found)} keys", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--watch-modules", type=Path, required=True)
    parser.add_argument("--cache", type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as temporary:
        verify((args.cache or Path(temporary)).resolve(), args.watch_modules.resolve())
