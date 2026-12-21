#!/usr/bin/env python3
"""Copy only the verified clean profile into a separate mobile product."""

import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Tools/AlternativeAssets"))
import fan_catalogue

MANIFEST = "ultimate-lemmix-mobile-resources.json"
RECEIPT = "ultimate-lemmix-resource-receipt.json"
FOLDERS = {"AlternativeAssets", "Fonts", "Music", "Licences", "Provenance", "Integration",
           "Localization.bundle", "About", "GameCenter", "Hints", "Progression", "Trolley", "Ports", "MenuArtwork", "LoadingIntros"} | fan_catalogue.FOLDERS
WIDGET_FOLDERS = {"AlternativeAssets", "Fonts", "Licences", "Provenance"}
FOLDERS.add("SequelFanPacks")


def checked_path(name):
    path = PurePosixPath(name)
    if not name or path.is_absolute() or "\\" in name or any(part in ("", ".", "..") for part in name.split("/")):
        raise ValueError("A mobile resource path is unsafe.")
    if name == "ultimate-lemmix-data-inventory.json":
        return path
    if path.parts[0] not in FOLDERS or (path.parts[0] == "Ports" and path.parts[1:2] != ("ultimate_lemmix_starter",)):
        raise ValueError("A mobile resource is outside the clean profile.")
    return path


def read_checked(root, row):
    relative = checked_path(row["path"])
    path = root.joinpath(*relative.parts)
    if any(parent.is_symlink() for parent in (path, *path.parents) if parent == root or root in parent.parents):
        raise ValueError("A mobile resource path contains a link.")
    data = path.read_bytes()
    if len(data) != row["bytes"] or hashlib.sha256(data).hexdigest() != row["sha256"]:
        raise ValueError("A prepared mobile resource changed: " + row["path"])
    return data


def check_destination_path(root, name):
    target = root.joinpath(*checked_path(name).parts)
    if any(parent.is_symlink() for parent in (target, *target.parents) if parent == root or root in parent.parents):
        raise ValueError("A product resource path contains a link.")
    return target


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--destination", type=Path, required=True)
    parser.add_argument("--scope", choices=("app", "widget"), required=True)
    args = parser.parse_args()
    if args.source.is_symlink() or args.destination.is_symlink():
        raise ValueError("The mobile resource root must not be a link.")
    if args.destination.name not in {"UltimateLemmixIOS.app", "UltimateLemmixTVOS.app", "UltimateLemmixVision.app", "DeskClockWidget.appex"}:
        raise ValueError("Copy resources only into the separate Ultimate Lemmix mobile products.")
    manifest = json.loads((args.source / MANIFEST).read_bytes())
    fixture = manifest.get("kind") == "ultimate-lemmix-ios-source-fixture"
    vision_app = args.destination.name == "UltimateLemmixVision.app"
    full_store_profile = vision_app or os.environ.get("ULTIMATE_LEMMIX_RELEASE_CHECKS") == "1"
    if fixture and (os.environ.get("IOS_SOURCE_GATE_ONLY") != "1" or os.environ.get("CODE_SIGNING_ALLOWED") != "NO"
                    or full_store_profile
                    or args.destination.name not in {"UltimateLemmixIOS.app", "DeskClockWidget.appex"}):
        raise ValueError("The iOS source fixture requires an unsigned iOS source check.")
    if (not fixture and manifest.get("kind") != "ultimate-lemmix-full-game-mobile-resources") or manifest.get("schemaVersion") != 1:
        raise ValueError("The full-game mobile resource manifest is invalid.")
    rows = manifest["files"]
    if full_store_profile:
        folders = {row["path"].split("/", 1)[0] for row in rows}
        required = fan_catalogue.FOLDERS | {"SequelFanPacks"}
        if not required <= folders or "Ports" in folders:
            raise ValueError("The Store requires the full approved catalogue, not a starter-only profile. "
                             "Run prepare_resources.py --store with the approved inputs.")
    if full_store_profile or any(row["path"].split("/", 1)[0] in fan_catalogue.FOLDERS for row in rows):
        fan_catalogue.verify_manifest(rows)
    expected = {row["path"] for row in rows}
    actual = set()
    for path in args.source.rglob("*"):
        if path.is_symlink():
            raise ValueError("The mobile resource profile contains a link.")
        if path.is_file():
            actual.add(path.relative_to(args.source).as_posix())
    if len(expected) != len(rows) or actual != expected | {MANIFEST}:
        raise ValueError("The mobile resource inventory has extra or missing files.")
    # Verify the whole input profile even when an extension needs only its artwork.
    verified = {row["path"]: read_checked(args.source, row) for row in rows}
    if not fixture:
        sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Tools/LoadingIntros"))
        from loading_intro_resources import verify_packaged as verify_loading_intros
        verify_loading_intros(verified)
    if any(path.startswith("NeoLemmix/") for path in verified):
        from neo_starter import verify_starter
        verify_starter(verified, require_community=not fixture)
    elif full_store_profile:
        raise ValueError("The release is missing the NeoLemmix catalogue.")
    if not fixture:
        from sequel_packs import verify_packaged as verify_sequel_packs
        verify_sequel_packs(verified)
    if full_store_profile:
        from prepare_project_pixel import verify_packaged_font
        verify_packaged_font(verified)
    selected = [row for row in rows if args.scope == "app" or PurePosixPath(row["path"]).parts[0] in WIDGET_FOLDERS]
    chosen = {row["path"] for row in selected}
    receipt = args.destination / RECEIPT
    if receipt.is_symlink():
        raise ValueError("The product resource receipt must not be a link.")
    previous = json.loads(receipt.read_bytes())["files"] if receipt.is_file() else []
    if {row["path"] for row in previous} - chosen:
        raise ValueError("The resource profile changed. Clean this derived product before rebuilding.")
    old = {row["path"]: row for row in previous}
    for row in previous:
        read_checked(args.destination, row)
    for prohibited in ("MacArtwork", "AmigaArtwork", "BetaGameData"):
        if (args.destination / prohibited).exists():
            raise ValueError("The product contains resources outside the clean profile.")
    for family in FOLDERS:
        directory = args.destination / family
        if directory.is_symlink():
            raise ValueError("A product resource folder must not be a link.")
        for path in directory.rglob("*"):
            if path.is_symlink() or (path.is_file() and path.relative_to(args.destination).as_posix() not in old):
                raise ValueError("The product contains an untracked resource. Clean this derived product before rebuilding.")
    for row in selected:
        target = check_destination_path(args.destination, row["path"])
        if target.exists() and row["path"] not in old:
            raise ValueError("A mobile resource would replace an untracked file: " + row["path"])
    args.destination.mkdir(parents=True, exist_ok=True)
    for row in selected:
        target = check_destination_path(args.destination, row["path"])
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(verified[row["path"]])
    receipt.write_text(json.dumps({"schemaVersion": 1, "scope": args.scope, "files": selected}, indent=2, sort_keys=True) + "\n")
    profile = "source fixture" if fixture else "full-game"
    print(f"Copied {len(selected)} verified {profile} {args.scope} resources.")


if __name__ == "__main__":
    main()
