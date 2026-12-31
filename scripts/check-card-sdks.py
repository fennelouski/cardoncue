"""Typecheck the exact Swift membership in the Xcode project, one target at a time.

Requires installed Apple SDKs and an existing QRCodeGenerator watchOS module.
No dependency resolution, signing, packaging or simulator is performed.
"""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / "CardOnCue.xcodeproj" / "project.pbxproj"
TARGETS = {
    "CardOnCue Watch App": ("watchos", "watchos10.0"),
    "CardOnCue Share": ("iphoneos", "ios17.0"),
    "CardOnCue Mac": ("macosx", "macosx14.0"),
    "CardOnCue Vision": ("xros", "xros1.0"),
    "CardOnCue": ("iphoneos", "ios17.0"),
}


def sources():
    objects = json.loads(subprocess.check_output(
        ["plutil", "-convert", "json", "-o", "-", str(PROJECT)]
    ))["objects"]
    parents = {child: key for key, item in objects.items() if item["isa"] == "PBXGroup"
               for child in item.get("children", [])}

    def path(key):
        parent = path(parents[key]) if key in parents else ROOT
        return parent / objects[key].get("path", "")

    targets = {item["name"]: item for item in objects.values() if item["isa"] == "PBXNativeTarget"}
    result = {}
    for name in TARGETS:
        result[name] = [path(objects[entry]["fileRef"]) for phase in targets[name]["buildPhases"]
                        if objects[phase]["isa"] == "PBXSourcesBuildPhase" for entry in objects[phase]["files"]]
        if not result[name] or len(set(result[name])) != len(result[name]):
            raise ValueError(f"Missing or duplicate sources for {name}")
        for file in result[name]:
            if file.suffix != ".swift" or not file.is_file():
                raise ValueError(f"Check build phase entry {file}")
    return result


def check(modules, cache):
    files = sources()
    for debug in (False, True):
        for name, (sdk, target) in TARGETS.items():
            if debug and not any(file.name == "CardCloudSync.swift" for file in files[name]):
                continue
            sdk_path = subprocess.check_output(["xcrun", "--sdk", sdk, "--show-sdk-path"], text=True).strip()
            command = ["nice", "-n", "15", "xcrun", "swiftc", "-typecheck", "-whole-module-optimization",
                       "-j", "1", "-module-cache-path", str(cache / ("cache-" + sdk)), "-swift-version", "5",
                       "-parse-as-library", "-module-name", "CardOnCue", "-target", "arm64-apple-" + target,
                       "-sdk", sdk_path]
            if sdk == "watchos":
                command.extend(["-I", str(modules)])
            if debug:
                command.extend(["-D", "DEBUG"])
            subprocess.run(command + [str(file) for file in files[name]], check=True, cwd=ROOT)
            mode = "DEBUG" if debug else "no DEBUG"
            print(f"PASS {name} ({mode}) {target} / {len(files[name])} Swift sources", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--watch-modules", required=True, type=Path,
                        help="Existing product directory containing QRCodeGenerator.swiftmodule")
    parser.add_argument("--cache", type=Path, help="Optional existing parent for reusable SDK caches")
    args = parser.parse_args()
    watch_modules = args.watch_modules.resolve()
    if not (watch_modules / "QRCodeGenerator.swiftmodule").is_dir():
        parser.error("Provide a previously built watchOS QRCodeGenerator module directory")
    if args.cache:
        check(watch_modules, args.cache.resolve())
    else:
        with tempfile.TemporaryDirectory() as temporary:
            check(watch_modules, Path(temporary).resolve())
