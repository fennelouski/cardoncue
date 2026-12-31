"""Regression tests using isolated copies of prepared resources. No translation or network access."""
import contextlib
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
import localization_audit as audit


class Localizations(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.directory = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.directory.cleanup)
        cls.root = Path(cls.directory.name)
        shutil.copytree(audit.ROOT / "Localization", cls.root / "Localization")
        files = ["CardOnCue/Info.plist", "CardOnCue.xcodeproj/project.pbxproj"]
        files += [str(p.relative_to(audit.ROOT)) for p in audit.ROOT.glob("CardOnCue/*.lproj/*.strings")]
        for name in files:
            (cls.root / name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(audit.ROOT / name, cls.root / name)

    def modify(self, path, transform):
        path = self.root / path
        original = path.read_text()
        self.addCleanup(path.write_text, original)
        path.write_text(transform(original))

    def preflight(self):
        return subprocess.run(["/bin/sh", audit.ROOT / "scripts/check-prepared-localizations.sh"],
                              env=dict(os.environ, SRCROOT=str(self.root)), capture_output=True).returncode

    def check(self):
        with contextlib.redirect_stdout(io.StringIO()):
            return audit.audit(self.root)

    def test_valid(self):
        self.assertEqual(self.preflight(), 0)
        self.assertEqual(self.check(), 0)

    def test_missing_locale(self):
        path = self.root / "CardOnCue/ja.lproj/Localizable.strings"
        contents = path.read_bytes()
        self.addCleanup(path.write_bytes, contents)
        path.unlink()
        self.assertNotEqual(self.preflight(), 0)
        with self.assertRaises(FileNotFoundError):
            self.check()

    def test_placeholder(self):
        self.modify("CardOnCue/ja.lproj/Localizable.strings", lambda s: s.replace("%d", "%@", 1))
        with self.assertRaisesRegex(ValueError, "format mismatch"):
            self.check()

    def test_duplicate_key(self):
        self.modify("CardOnCue/nl.lproj/Localizable.strings", lambda s: s + '"Cards" = "Kaarten";\n')
        with self.assertRaisesRegex(ValueError, "duplicate key"):
            self.check()

    def test_missing_permission(self):
        self.modify("CardOnCue/ar.lproj/InfoPlist.strings", lambda s: s.split("\n", 1)[1])
        with self.assertRaisesRegex(ValueError, "missing 1 strings"):
            self.check()

    def test_keyword_byte_limit(self):
        def over_limit(s):
            items = json.loads(s)
            items["ja"]["macOS"]["keywords"] = "旅" * 34
            return json.dumps(items)
        self.modify("Localization/store.json", over_limit)
        with self.assertRaisesRegex(ValueError, "100 bytes"):
            self.check()

    def test_localized_exclusion(self):
        def prohibited(s):
            items = json.loads(s)
            items["fr-CA"]["visionOS"]["promotionalText"] = "Réglages"
            return json.dumps(items)
        self.modify("Localization/store.json", prohibited)
        with self.assertRaisesRegex(ValueError, "prohibited marketing term"):
            self.check()

    def test_missing_store_locale(self):
        self.modify("Localization/store.json", lambda s: json.dumps({k:v for k,v in json.loads(s).items() if k != "bn-BD"}))
        with self.assertRaisesRegex(ValueError, "store locale list"):
            self.check()

    def test_formats(self):
        self.assertEqual(audit.signature("%@ %lld%%"), audit.signature("%%%2$lld %1$@"))
        self.assertNotEqual(audit.signature("%d / %d"), audit.signature("%d"))
        with self.assertRaises(ValueError):
            audit.signature("%s")


if __name__ == "__main__":
    unittest.main(verbosity=2)
