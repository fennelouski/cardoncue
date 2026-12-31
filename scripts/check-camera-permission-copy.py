#!/usr/bin/env python3
"""Verify all existing iOS locales ship truthful camera usage text through the Xcode project."""
import json
import plistlib
import re
import subprocess
from pathlib import Path

root = Path(__file__).resolve().parents[1]
app = root / "CardOnCue"
locales = sorted(x.name[:-6] for x in app.glob("*.lproj") if (x / "Localizable.strings").is_file())
project = root / "CardOnCue.xcodeproj/project.pbxproj"
pbx = project.read_text()
group = re.search(
    r"C4D7186CBDFD4803A3FD32A9 /\* InfoPlist\.strings \*/ = \{\s*isa = PBXVariantGroup;\s*children = \((.*?)\);",
    pbx, re.S,
).group(1)
ids = re.findall(r"([0-9A-F]{24}) /\* ([^*]+) \*/", group)
assert len(ids) == len(locales) and {n for i, n in ids} == set(locales)
assert len({i for i, n in ids}) == len(locales)
assert {x.parent.name[:-6] for x in app.glob("*.lproj/InfoPlist.strings")} == set(locales)
info = plistlib.loads((app / "Info.plist").read_bytes())
assert set(info["UISupportedInterfaceOrientations~ipad"]) == {
    "UIInterfaceOrientation" + orientation
    for orientation in ("Portrait", "PortraitUpsideDown", "LandscapeLeft", "LandscapeRight")
}
base = info["NSCameraUsageDescription"]
assert base == "Use your camera to scan card barcodes. A photo may be saved with the card."
for locale in locales:
    path = app / (locale + ".lproj") / "InfoPlist.strings"
    values = json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", str(path)]))
    text = values["NSCameraUsageDescription"]
    assert isinstance(text, str) and text.strip() and "never saved" not in text.lower(), locale
    file_id = next(i for i, n in ids if n == locale)
    assert re.search(r"\b" + file_id + r" /\* " + re.escape(locale)
                     + r" \*/ = \{[^\n]*?path = \"?" + re.escape(locale)
                     + r"\.lproj/InfoPlist\.strings\"?;", pbx), locale
    if locale.startswith("en"):
        assert text == base
    if locale in ("nl", "nl-BE"):
        assert "NSLocationAlwaysAndWhenInUseUsageDescription" in values
subprocess.run(["plutil", "-lint", str(project)], check=True)
print(f"PASS {len(locales)} camera permission localizations and Xcode variant references")
