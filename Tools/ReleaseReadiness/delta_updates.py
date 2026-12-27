#!/usr/bin/env python3
"""Stage recent shipped archives and require direct signed deltas for skipped versions."""

import argparse
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
from urllib.parse import quote, unquote, urlparse, urlsplit, urlunsplit
from xml.etree import ElementTree as ET
import zipfile
from xml.sax.saxutils import escape

from automatic_updates import (DELTA_BASE_COUNT, SPARKLE_NAMESPACE as NS, item_build,
                               required_delta_items, validate_appcast, validate_delta_coverage)


def build_of(item):
    return item_build(item)


def archive_build(archive):
    with zipfile.ZipFile(archive) as source:
        names = [name for name in source.namelist()
                 if name.count("/") == 2 and name.endswith(".app/Contents/Info.plist")]
        if len(names) != 1:
            raise ValueError("The update archive must contain one application.")
        return int(plistlib.loads(source.read(names[0]))["CFBundleVersion"])


def prepare_base(root, updates, feed, explicit=None):
    archives = list(updates.glob("*.zip"))
    if not archives:
        raise ValueError("No full update archive is ready.")
    build = max(archive_build(archive) for archive in archives)
    items = ET.parse(feed).getroot().findall("./channel/item") if feed.exists() else []
    bases = required_delta_items(items, build)
    ready = []
    for index, previous in enumerate(bases):
        enclosure = previous.find("enclosure")
        name = Path(unquote(urlparse(enclosure.get("url")).path)).name
        candidates = ([explicit] if explicit and index == 0 else
                      [updates / name, root / ".build/updates" / name,
                       *sorted((root / ".build").glob(f"release-*/updates/{name}"))])
        available = [path for path in candidates if path and path.is_file()]
        if not available:
            raise ValueError(f"Missing shipped build {build_of(previous)} archive. "
                             "Place its full signed ZIP in the update directory. "
                             "PREVIOUS_UPDATE_ZIP can override the latest base; all recent bases are required.")
        archive = next((path for path in available if path.name == name
                        and str(path.stat().st_size) == enclosure.get("length")), None)
        if archive is None:
            raise ValueError(f"Shipped build {build_of(previous)} archive name or length differs from the published feed.")
        if archive_build(archive) != build_of(previous):
            raise ValueError(f"Shipped build {build_of(previous)} archive contains the wrong application build.")
        ready.append((archive, updates / name, build_of(previous)))
    for archive, target, base in ready:
        if archive.resolve() != target.resolve():
            # APFS clones avoid copying gigabytes of unchanged soundtrack data.
            result = subprocess.run(["cp", "-c", str(archive), str(target)], capture_output=True)
            if result.returncode:
                shutil.copy2(archive, target)
        print(f"Delta base: shipped build {base} ({target.name})")


def delta_assets(feed, build, directory, *, full_only_receipt=None, previous_feed=None, commit=None):
    if full_only_receipt is not None:
        if previous_feed is None:
            raise ValueError("Full-only requires the exact previous feed.")
        from full_update_only import verify_feed
        verify_feed(full_only_receipt, previous_feed, feed, build, commit=commit, directory=directory)
        return []
    if previous_feed is not None or commit is not None:
        raise ValueError("Full-only arguments require an explicit receipt.")
    validate_appcast(feed)
    items = ET.parse(feed).getroot().findall("./channel/item")
    matches = [item for item in items if build_of(item) == build]
    if len(matches) != 1:
        raise ValueError("The feed needs exactly one entry for the target build.")
    deltas = matches[0].findall(f"{{{NS}}}deltas/enclosure")
    validate_delta_coverage(items, build)
    paths = []
    for delta in deltas:
        name = Path(unquote(urlparse(delta.get("url")).path)).name
        if not name.endswith(".delta") or name in (".delta", "..delta"):
            raise ValueError("Delta enclosure must name a .delta asset.")
        path = directory / name
        if not path.is_file() or path.is_symlink():
            raise ValueError(f"Missing local delta asset: {name}")
        if str(path.stat().st_size) != delta.get("length"):
            raise ValueError(f"Delta asset length differs from the signed feed: {name}")
        paths.append(path)
    return paths


def preserve_published_items(previous, generated, build):
    if not previous.exists() or not previous.stat().st_size:
        return
    old_text = previous.read_text()
    new_text = generated.read_text()
    pattern = re.compile(r"<item\b[^>]*>.*?</item>", re.S)

    def keyed(text):
        root_open = re.search(r"<rss\b[^>]*>", text).group()
        return {build_of(ET.fromstring(f"{root_open}{block}</rss>")[0]): block
                for block in pattern.findall(text)}

    old, new = keyed(old_text), keyed(new_text)
    # Sparkle can rewrite a base archive URL with the new release's prefix.
    # Keep every published base item (including its notes and older deltas).
    for key, block in old.items():
        if key == build:
            continue
        if key in new:
            new_text = new_text.replace(new[key], block, 1)
        else:
            new_text = new_text.replace("</channel>", block + "\n</channel>", 1)
    generated.write_text(new_text)


def normalize_delta_names(feed, build, directory):
    validate_appcast(feed)
    text = feed.read_text()
    tree = ET.fromstring(text)
    item = next(item for item in tree.findall("./channel/item") if build_of(item) == build)
    for delta in item.findall(f"{{{NS}}}deltas/enclosure"):
        url = delta.get("url")
        parts = urlsplit(url)
        old_name = Path(unquote(parts.path)).name
        # GitHub rewrites spaces in asset names. Use a stable portable filename
        # while leaving Sparkle's cached original available for the next run.
        name = f"UltimateLemmings-build{build}-from{delta.get(f'{{{NS}}}deltaFrom')}.delta"
        source, target = directory / old_name, directory / name
        if source != target:
            shutil.copy2(source, target)
        new_url = urlunsplit(parts._replace(path=parts.path.rsplit("/", 1)[0] + "/" + quote(name)))
        text = text.replace(escape(url), escape(new_url))
    feed.write_text(text)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("base-count")
    prepare = sub.add_parser("prepare")
    prepare.add_argument("root", type=Path)
    prepare.add_argument("updates", type=Path)
    prepare.add_argument("feed", type=Path)
    prepare.add_argument("--previous", type=Path)
    assets = sub.add_parser("assets")
    assets.add_argument("feed", type=Path)
    assets.add_argument("build", type=int)
    assets.add_argument("directory", type=Path)
    assets.add_argument("--full-only-receipt", type=Path)
    assets.add_argument("--previous-feed", type=Path)
    assets.add_argument("--commit")
    missing = sub.add_parser("verify-missing")
    missing.add_argument("receipt", type=Path)
    missing.add_argument("previous_feed", type=Path)
    missing.add_argument("build", type=int)
    missing.add_argument("commit")
    preserve = sub.add_parser("preserve")
    preserve.add_argument("previous", type=Path)
    preserve.add_argument("generated", type=Path)
    preserve.add_argument("build", type=int)
    normalize = sub.add_parser("normalize")
    normalize.add_argument("feed", type=Path)
    normalize.add_argument("build", type=int)
    normalize.add_argument("directory", type=Path)
    args = parser.parse_args()
    if args.command == "base-count":
        print(DELTA_BASE_COUNT)
    elif args.command == "verify-missing":
        from full_update_only import validate_receipt
        validate_receipt(args.receipt, args.previous_feed, args.build, commit=args.commit)
    elif args.command == "prepare":
        prepare_base(args.root, args.updates, args.feed, args.previous)
    elif args.command == "preserve":
        preserve_published_items(args.previous, args.generated, args.build)
    elif args.command == "normalize":
        normalize_delta_names(args.feed, args.build, args.directory)
    else:
        for path in delta_assets(args.feed, args.build, args.directory, full_only_receipt=args.full_only_receipt,
                                 previous_feed=args.previous_feed, commit=args.commit):
            print(path)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, zipfile.BadZipFile) as error:
        raise SystemExit(f"FAILED: {error}")
