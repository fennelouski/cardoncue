#!/usr/bin/env python3
"""Check prepared native translations, Xcode membership and store text offline."""
import argparse
from collections import Counter
import json
from pathlib import Path
import plistlib
import re
import subprocess
import sys
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parents[1]
TARGETS = {"CardOnCue", "CardOnCue Share", "CardOnCue Watch App", "CardOnCue Mac", "CardOnCue Vision"}
PLATFORMS = ("iOS", "macOS", "visionOS")
REFERENCE = set("""ar-SA bn-BD ca zh-Hans zh-Hant hr cs da nl-NL en-AU en-CA en-GB en-US fi
fr-FR fr-CA de-DE el gu-IN he hi hu id it ja kn-IN ko ms ml-IN mr-IN no or-IN pl pt-BR
pt-PT pa-IN ro ru sk sl-SI es-MX es-ES sv ta-IN te-IN th tr uk ur-PK vi""".split())
FORMATS = re.compile(r"%(?:%|(?:(\d+)\$)?(lld|d|@))")
ENTRY = re.compile(r'^("(?:[^"\\]|\\.)*")\s*=\s*("(?:[^"\\]|\\.)*");$')
# A localized key can have a different case or a localized synonym in the UI.
# Also check frequent store-copy spellings independent of the supplied tables.
BLOCKED = """settings|réglages|paramètres|ajustes|configuración|configuració|einstellungen|instellingen|impostazioni|configurações|definições|indstillinger|innstillinger|inställningar|asetukset|ustawienia|nastavení|nastavenia|nastavitve|postavke|configurări|setări|beállítások|ρυθμίσεις|настройки|налаштування|ayarlar|إعدادات|הגדרות|設定|设置|설정|pengaturan|tetapan|cài đặt|การตั้งค่า|सेटिंग्स|সেটিংস|સેટિંગ્સ|ಸೆಟ್ಟಿಂಗ್‌ಗಳು|ക്രമീകരണങ്ങൾ|सेटिंग्ज|ସେଟିଂସ୍|ਸੈਟਿੰਗਾਂ|அமைப்புகள்|సెట్టింగ్‌లు|ترتیبات""".split('|')


def require(condition, message):
    if not condition:
        raise ValueError(message)


def unique(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, f"duplicate key {key!r}")
        result[key] = value
    return result


def read(path):
    return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique)


def table(path):
    pairs = []
    for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip() or line.strip().startswith("/*") and line.strip().endswith("*/"):
            continue
        match = ENTRY.fullmatch(line.strip())
        require(match, f"{path}:{n} invalid strings entry")
        key, value = map(json.loads, match.groups())
        require(key and value.strip() and "\ufffd" not in value, f"{path}:{n} empty or invalid text")
        pairs.append((key, value))
    return unique(pairs)


def signature(value):
    # Preserve argument number and type, including any explicit reordering.
    tokens, ordinal = Counter(), 0
    for match in FORMATS.finditer(value):
        position, kind = match.groups()
        if kind:
            ordinal += 1
            tokens[(int(position or ordinal), kind)] += 1
        else:
            tokens["%%"] += 1
    require("%" not in FORMATS.sub("", value), f"invalid format specifier in {value!r}")
    return tokens


def check_project(root, available):
    path = root / "CardOnCue.xcodeproj/project.pbxproj"
    pbx = json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", path]))
    objects = pbx["objects"]
    regions = objects[pbx["rootObject"]]["knownRegions"]
    require(set(regions) >= available and len(set(regions)) == len(regions), "incorrect knownRegions")
    groups = {}
    for table_name in ("Localizable.strings", "InfoPlist.strings"):
        ids = [i for i, item in objects.items() if item["isa"] == "PBXVariantGroup" and item["name"] == table_name]
        require(len(ids) == 1, f"{table_name} variant group")
        groups[table_name] = ids[0]
        paths = [objects[i]["path"] for i in objects[ids[0]]["children"]]
        require(len(paths) == len(available) and set(paths) == {f"{x}.lproj/{table_name}" for x in available},
                f"{table_name} resources differ from locale folders")
    targets = {o["name"]: o for o in objects.values() if o["isa"] == "PBXNativeTarget"}
    for name in TARGETS:
        phases = [objects[i] for i in targets[name]["buildPhases"]]
        refs = [objects[i].get("fileRef") for phase in phases if phase["isa"] == "PBXResourcesBuildPhase"
                for i in phase["files"]]
        require(refs.count(groups["Localizable.strings"]) == 1, f"{name} needs a single strings group")
        require(refs.count(groups["InfoPlist.strings"]) == int(name == "CardOnCue"), f"{name} permission resources")
        require(any("$(SRCROOT)/Localization/Resources.xcfilelist" in phase.get("inputFileListPaths", [])
                    for phase in phases), f"{name} missing localization preflight")
    inputs = (root/"Localization/Resources.xcfilelist").read_text().splitlines()
    expected = {f"$(SRCROOT)/CardOnCue/{x}.lproj/{t}" for x in available for t in groups}
    require(len(inputs) == len(expected) and set(inputs) == expected, "stale build input list")
    print(f"PASS {len(available)} native folders, both variant groups, five resource phases and build input lists")


def check_store(entries, locales, tables):
    require(set(entries) == REFERENCE, "store locale list is incomplete or unexpected")
    for code, item in entries.items():
        require(2 <= len(item["name"]) <= 30 and 0 < len(item["subtitle"].strip()) <= 30, f"{code} title limits")
        blocked = BLOCKED + [tables[locales[code]]["Settings"].casefold()]
        for platform in PLATFORMS:
            row = item[platform]
            label = f"{code} {platform}"
            for key, maximum in [("description", 4000), ("promotionalText", 170)]:
                require(0 < len(row[key].strip()) and len(row[key]) <= maximum, f"{label} {key} length")
            require(len(row["keywords"].encode("utf-8")) <= 100, f"{label} keywords exceed 100 bytes")
            terms = row["keywords"].split(",")
            require(all(len(t.strip()) >= 2 and t == t.strip() for t in terms) and len(terms) == len(set(terms)),
                    f"{label} invalid keyword list")
            for url in (item["privacyPolicyUrl"], row["supportUrl"], row["marketingUrl"]):
                require(urlparse(url).scheme == "https" and urlparse(url).hostname, f"{label} invalid URL")
            copy = " ".join([item["name"], item["subtitle"], row["description"], row["promotionalText"],
                             row["keywords"], row.get("whatsNew", "")]).casefold()
            if not code.startswith("en-"):
                for field in ("description", "promotionalText", "keywords"):
                    require(row[field] != entries["en-US"][platform][field], f"{label} English {field}")
                require(item["subtitle"] != entries["en-US"]["subtitle"], f"{label} English subtitle")
            for word in blocked:
                require(word not in copy, f"{label} prohibited marketing term {word!r}")
    print(f"PASS {len(entries)} App Store locales × 3 platform versions, title and copy limits, "
          "UTF-8 keyword bytes, marketing exclusions and URL syntax")


def audit(root, report=None):
    local = root / "Localization"
    app = root / "CardOnCue"
    locales = read(local / "apple-locales.json")
    require(set(locales) == REFERENCE and len(set(locales.values())) == 50, "expected 50 distinct Apple locales")
    targets = read(local / "release-keys.json")
    require(set(targets) == TARGETS and all(targets.values()), "incomplete Swift release inventory")
    keys = set().union(*targets.values())
    same = read(local / "invariant-terms.json")
    require(set(same) <= keys, "obsolete invariant term")
    info_keys = {k for k in plistlib.loads((app / "Info.plist").read_bytes()) if k.endswith("UsageDescription")}
    folders = {p.stem: p for p in app.glob("*.lproj")}
    required = set(locales.values()) | {"en"}
    require(required <= folders.keys(), f"missing locales {sorted(required - folders.keys())}")
    check_project(root, set(folders))
    tables, usage = {}, {}
    for x, folder in folders.items():
        tables[x] = table(folder / "Localizable.strings")
        usage[x] = table(folder / "InfoPlist.strings")
    base = tables["en"]
    require(keys <= base.keys(), "missing English source entries")
    problems, extras = [], {}
    for x in sorted(folders):
        data = tables[x]
        missing = sorted(keys - data.keys()) + sorted(info_keys - usage[x].keys())
        if x not in required and missing:
            extras[x] = missing
            continue
        if missing:
            problems.append(f"{x} missing {len(missing)} strings, starting with {missing[:3]}")
        for k in sorted(keys & data.keys()):
            value = data[k]
            if signature(value) != signature(base[k]):
                problems.append(f"{x} format mismatch for {k}")
            if not x.startswith("en") and value == base[k]:
                allowed = same.get(k, [])
                aliases = {"de-CH":"de","de-AT":"de","es-US":"es","es-419":"es","fr-BE":"fr","fr-CH":"fr",
                           "it-CH":"it","nb":"no","nl-BE":"nl","zh":"zh-Hans","zh-CN":"zh-Hans",
                           "zh-HK":"zh-Hant","zh-TW":"zh-Hant"}
                if "*" not in allowed and aliases.get(x, x) not in allowed:
                    problems.append(f"{x} unreviewed English for {k}")
            if re.search(r"\[|\]|\||\ufffd|\bTODO\b", value):
                problems.append(f"{x} editor artifact in {k}")
            if x not in ("ru", "uk") and re.search(r"[А-Яа-я]", value):
                problems.append(f"{x} unexpected Cyrillic in {k}")
            if x not in ("ar","ur") and re.search(r"[\u0620-\u064a]", value):
                problems.append(f"{x} unexpected Arabic script in {k}")
        if not x.startswith("en"):
            for k in info_keys & usage[x].keys():
                if usage[x][k] == usage["en"][k]:
                    problems.append(f"{x} English permission prompt {k}")
    require(not problems, "\n".join(problems[:20]))
    check_store(read(local / "store.json"), locales, tables)
    print(f"PASS {len(keys)} distinct release keys × 50 store locales, {len(info_keys)} permissions per locale, "
          "placeholder signatures, duplicates and source-language checks")
    for name, inventory in targets.items():
        print(f"PASS {name} · {len(inventory)} release keys × 50 locales")
    print(f"Additional native resources outside the store matrix with outstanding entries ({len(extras)}) "
          + ", ".join(sorted(extras)))
    if report:
        report.write_text(json.dumps({"appStoreToNative":locales, "releaseKeyCounts":{n:len(v) for n,v in targets.items()},
            "extraNativeLocalesWithGaps":extras}, ensure_ascii=False, indent=2)+"\n")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()
    try:
        return audit(ROOT, args.report)
    except (ValueError, KeyError, OSError, subprocess.CalledProcessError) as error:
        print(f"FAIL {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
