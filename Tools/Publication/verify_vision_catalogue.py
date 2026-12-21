#!/usr/bin/env python3
"""Verify that the iOS and visionOS app bundles contain the same approved catalogue."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Tools/AlternativeAssets"))

import fan_catalogue
import neo_community
import sequel_packs


FOLDERS = fan_catalogue.FOLDERS | {sequel_packs.FOLDER}
RECEIPT = "ultimate-lemmix-resource-receipt.json"
BUNDLES = {
    "ios": ("academy.glasscode.ultimatelemmix", {"iPhoneOS", "iPhoneSimulator"}),
    "visionos": ("academy.glasscode.ultimatelemmix.vision", {"XROS", "XRSimulator"}),
}


def row(path, data):
    return {"path": path, "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()}


def verify_bundle(app, expected, platform):
    identifier, platforms = BUNDLES[platform]
    metadata = plistlib.loads((app / "Info.plist").read_bytes())
    if metadata.get("CFBundleIdentifier") != identifier or not platforms.intersection(
            metadata.get("CFBundleSupportedPlatforms", [])):
        raise ValueError(f"{app}: not the Ultimate Lemmix {platform} app.")
    legacy = app / "Ports"
    if app.is_symlink() or (app / RECEIPT).is_symlink() or legacy.exists() or legacy.is_symlink():
        raise ValueError(f"{app}: links and legacy Ports must not be in the Store app.")
    receipt = json.loads((app / RECEIPT).read_bytes())
    if receipt.get("schemaVersion") != 1 or receipt.get("scope") != "app":
        raise ValueError(f"{app}: expected a full app resource receipt.")
    selected = [item for item in receipt["files"] if item["path"].split("/", 1)[0] in FOLDERS]
    actual = {item["path"]: item for item in selected}
    if len(actual) != len(selected) or actual != expected:
        missing = sorted(expected.keys() - actual.keys())
        extra = sorted(actual.keys() - expected.keys())
        changed = sorted(name for name in expected.keys() & actual.keys() if expected[name] != actual[name])
        raise ValueError(f"{app}: catalogue receipt differs: {len(missing)} missing, "
                         f"{len(extra)} unexpected, {len(changed)} changed. "
                         f"Examples: {(missing + extra + changed)[:5]}")
    on_disk = {}
    for folder in sorted(FOLDERS):
        directory = app / folder
        if directory.is_symlink():
            raise ValueError(f"{app}: linked catalogue folder: {folder}")
        for item in directory.rglob("*"):
            name = item.relative_to(app).as_posix()
            if item.is_symlink():
                raise ValueError(f"{app}: linked resource: {name}")
            if item.is_file():
                on_disk[name] = row(name, item.read_bytes())
    if on_disk != expected:
        raise ValueError(f"{app}: packaged catalogue does not match the verified receipt.")
    return {"bundle": identifier, "version": metadata["CFBundleShortVersionString"],
            "build": metadata["CFBundleVersion"], "catalogueFiles": len(on_disk)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ios-app", type=Path, required=True)
    parser.add_argument("--vision-app", type=Path, required=True)
    args = parser.parse_args()
    try:
        archive = Path(os.environ.get("LEMMINGS_V2_ASSET_ARCHIVE", ROOT / ".build/dependencies" / neo_community.V2_NAME))
        if not archive.is_file():
            raise ValueError("Set LEMMINGS_V2_ASSET_ARCHIVE to the existing verified v2 archive. This check does not download files.")
        payloads = fan_catalogue.resources() | sequel_packs.files()
        expected = {name: row(name, data) for name, data in payloads.items()}
        ios = verify_bundle(args.ios_app, expected, "ios")
        vision = verify_bundle(args.vision_app, expected, "visionos")
    except (KeyError, OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")
    print(json.dumps({"ios": ios, "visionos": vision, "approvedCatalogueMatch": True}, indent=2))


if __name__ == "__main__":
    main()
