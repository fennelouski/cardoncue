"""Stage public logo files from identity-checked Commons source records."""

import argparse
import hashlib
import io
import json
import re
import sys
import time
from datetime import datetime, timezone
from email.utils import parsedate_to_datetime
from pathlib import Path
from urllib.error import HTTPError
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener

from PIL import Image


ASSET_LIMIT = 512 * 1024
DOWNLOAD_LIMIT = 2 * 1024 * 1024
MEDIA_HOSTS = {"thumb.wikimedia.org", "upload.wikimedia.org"}
USER_AGENT = "CardOnCue-Catalog/1.0 (https://github.com/fennelouski/cardoncue)"
IMAGE_TYPES = {"PNG", "JPEG", "WEBP", "GIF"}


def media_url(url):
    parts = urlsplit(url)
    return (
        parts.scheme == "https"
        and parts.netloc in MEDIA_HOSTS
        and parts.path.startswith("/wikipedia/commons/")
        and not parts.query
        and not parts.fragment
    )


class CommonsRedirect(HTTPRedirectHandler):
    def redirect_request(self, request, response, code, message, headers, new_url):
        if not media_url(new_url):
            raise ValueError("unexpected media redirect")
        return super().redirect_request(request, response, code, message, headers, new_url)


def retry_delay(value):
    if not value:
        return 5
    if value.isdecimal():
        return int(value)
    try:
        return max(0, (parsedate_to_datetime(value) - datetime.now(timezone.utc)).total_seconds())
    except (TypeError, ValueError):
        return 5


def read_image(opener, source):
    if not media_url(source):
        raise ValueError("expected a Wikimedia Commons image URL")
    request = Request(source, headers={"User-Agent": USER_AGENT})
    for attempt in range(3):
        try:
            with opener.open(request, timeout=15) as response:
                if not response.headers.get_content_type().startswith("image/"):
                    raise ValueError("unexpected content type")
                data = response.read(DOWNLOAD_LIMIT + 1)
            if len(data) > DOWNLOAD_LIMIT:
                raise ValueError("source image too large")
            break
        except HTTPError as error:
            if error.code not in (429, 503) or attempt == 2:
                raise
            time.sleep(retry_delay(error.headers.get("Retry-After")))

    # Export a bounded raster, with no file metadata carried into the app.
    with Image.open(io.BytesIO(data)) as image:
        if image.format not in IMAGE_TYPES or image.width * image.height > 4_000_000:
            raise ValueError("unsupported raster source")
        image.thumbnail((256, 256))
        thumbnail = image.convert("RGBA")
        if not thumbnail.getbbox():
            raise ValueError("empty logo")
        thumbnail.info.clear()
        output = io.BytesIO()
        thumbnail.save(output, format="PNG", optimize=True)
    result = output.getvalue()
    if len(result) > ASSET_LIMIT:
        raise ValueError("raster exceeds asset limit")
    return result


def eligible(row):
    source = urlsplit(row["sourceURL"])
    return (
        re.fullmatch(r"Q[1-9]\d*", row["id"])
        and row["wikidataURL"] == "https://www.wikidata.org/wiki/" + row["id"]
        and row.get("reviewStatus") == "wikidata-and-commons-metadata"
        and row["license"] in {"pd", "cc-zero", "cc0"}
        and row.get("attributionRequired") is False
        and set(row.get("restrictions", [])) <= {"trademarked"}
        and (row["license"] != "pd" or str(row.get("publisherCopyrighted")).lower() == "false")
        and source.scheme == "https"
        and source.netloc == "commons.wikimedia.org"
        and source.path.startswith("/wiki/File:")
        and media_url(row["downloadURL"])
    )


def save_index(path, records):
    staged = path.with_suffix(".tmp")
    staged.write_text(json.dumps({"businesses": list(records.values())}, ensure_ascii=False, indent=2) + "\n")
    staged.replace(path)


def collect(inputs, output, limit):
    assets = output / "assets"
    assets.mkdir(parents=True, exist_ok=True)
    index = output / "staged-logo-sources.json"
    records = {}
    if index.exists():
        records = {row["id"]: row for row in json.loads(index.read_text())["businesses"]}
    opener = build_opener(CommonsRedirect())
    reached_target = True
    for path in inputs:
        source_data = json.loads(path.read_text())
        candidates = [row for row in source_data["businesses"] if eligible(row)]
        collected = 0
        for row in candidates:
            if collected >= limit:
                break
            previous = records.get(row["id"])
            if previous and previous["downloadURL"] == row["downloadURL"]:
                cached = assets / (previous["sha256"] + ".png")
                if cached.is_file() and hashlib.sha256(cached.read_bytes()).hexdigest() == previous["sha256"]:
                    collected += 1
                    continue
            try:
                time.sleep(0.25)
                data = read_image(opener, row["downloadURL"])
            except (OSError, ValueError) as error:
                print(f'{row["id"]}: {error}', file=sys.stderr)
                continue
            digest = hashlib.sha256(data).hexdigest()
            (assets / (digest + ".png")).write_bytes(data)
            records[row["id"]] = {**row, "sha256": digest, "assetBytes": len(data), "checkedOn": source_data["checkedOn"]}
            collected += 1
            if collected % 25 == 0:
                save_index(index, records)
                print(f"{path.name}: {collected} staged", flush=True)
        save_index(index, records)
        print(f"{path.name}: {collected} staged", flush=True)
        reached_target = reached_target and collected == limit
    return reached_target


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--limit-per-input", type=int, default=500)
    parser.add_argument("sources", type=Path, nargs="+")
    args = parser.parse_args()
    if not 1 <= args.limit_per_input <= 4000:
        parser.error("--limit-per-input must be between 1 and 4000")
    if not collect(args.sources, args.output, args.limit_per_input):
        sys.exit(1)
