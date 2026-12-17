"""Prepare the same NeoLemmix catalogue for every release."""

import argparse
from collections import Counter
import hashlib
import io
import json
import os
from pathlib import Path
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[2]
ARCHIVE = ROOT / "Resources/CommunityPacks/fiat-lem.zip"
SHA256 = "b85f7d7801898365196d0102b075779446daa3371e0e912563e5e57d13e96883"
CHARACTERS = ARCHIVE.with_name("neo-characters.zip")
CHARACTERS_SHA256 = "144cf9f40545c0618ba86b6101290900b4bd45bdff68731d826d5a135e5904d1"
PREFIX = "NeoLemmix/levels/Fiat Lem!/"
V2_NAME = "Ultimate-Lemmix-Restoration-Game-Assets-v2.zip"
V2_URL = "https://github.com/ErikVeland/Lemmings/releases/download/ultimate-lemmix-game-assets-2/" + V2_NAME
V2_SHA256 = "ccfbf3d0a86a167309280d292ab8ffdb9f34264e2a3d3de0cbe28131b5d19400"
V2_ROOT = "Ultimate-Lemmix-Restoration-Game-Assets/Resources/"
PACKS = {"Lemmings_Redux": 160, "NeoLemmix_Introduction_Pack": 120, "Original_Lemmings": 514, "Fiat Lem!": 80}


def verify_archive(path):
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    if digest.hexdigest() != V2_SHA256:
        raise ValueError("The v2 game data archive failed verification. Check " + str(path))


def game_archive():
    supplied = os.environ.get("LEMMINGS_V2_ASSET_ARCHIVE")
    path = Path(supplied) if supplied else ROOT / ".build/dependencies" / V2_NAME
    if supplied or path.exists():
        verify_archive(path)
        return path
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=path.parent) as temporary:
        download = Path(temporary) / V2_NAME
        subprocess.run(["curl", "--proto", "=https", "--fail", "--location", "--silent", "--show-error",
                        "--retry", "2", "--output", download, V2_URL], check=True)
        verify_archive(download)
        download.replace(path)
    return path


def fiat_files():
    data = ARCHIVE.read_bytes()
    if hashlib.sha256(data).hexdigest() != SHA256:
        raise ValueError("The Fiat Lem! archive differs from the pinned release.")
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        files = {"NeoLemmix/levels/" + name: archive.read(name)
                 for name in archive.namelist() if name.endswith((".nxlv", ".nxmi"))}
    if (any(not name.startswith(PREFIX) or ".." in Path(name).parts for name in files)
            or sum(name.endswith(".nxlv") for name in files) != 80):
        raise ValueError("The Fiat Lem! level inventory is invalid.")
    return files


def character_files():
    """Read the verified character sets for lemmings and pickup icons."""
    sprites = CHARACTERS.read_bytes()
    if hashlib.sha256(sprites).hexdigest() != CHARACTERS_SHA256:
        raise ValueError("The NeoLemmix character archive failed verification.")
    with zipfile.ZipFile(io.BytesIO(sprites)) as archive:
        return {name: archive.read(name) for name in archive.namelist()}


def community_files(*, include_fiat=True):
    """Read only the NeoLemmix subtree of the verified game data."""
    with zipfile.ZipFile(game_archive()) as archive:
        files = {name.removeprefix(V2_ROOT): archive.read(name) for name in archive.namelist()
                 if name.startswith(V2_ROOT + "NeoLemmix/") and not name.endswith("/")}
    if include_fiat:
        files.update(fiat_files())
    levels = Counter(name.split("/")[2] for name in files if name.startswith("NeoLemmix/levels/")
                     and name.endswith(".nxlv"))
    styles = sorted({name.split("/")[2] for name in files
                     if name.startswith("NeoLemmix/styles/") and name.count("/") >= 3})
    expected = PACKS if include_fiat else {k: v for k, v in PACKS.items() if k != "Fiat Lem!"}
    if levels != expected or len(styles) != 70:
        raise ValueError("The NeoLemmix release catalogue is incomplete.")
    files.update(character_files())
    manifest = "NeoLemmix/manifest.json"
    metadata = json.loads(files[manifest])
    sounds = metadata["soundSHA256"]
    if len(sounds) != 9 or any(hashlib.sha256(files["NeoLemmix/sound/" + name]).hexdigest() != digest
                               for name, digest in sounds.items()):
        raise ValueError("The NeoLemmix sound inventory is incomplete.")
    metadata["styles"] = styles
    metadata["levels"] = sum(levels.values())
    metadata["packs"] = [{"directory": name, "levels": levels[name]} for name in expected]
    metadata.pop("dmaStyleLevels", None)
    files[manifest] = (json.dumps(metadata, indent=2) + "\n").encode()
    return files


def stage(resources, *, include_fiat=True, checkout=None):
    root = resources / "NeoLemmix"
    if root.is_symlink() or (root.exists() and any(p.is_symlink() for p in root.rglob("*"))):
        raise ValueError("The NeoLemmix resource folder contains a link.")
    files = community_files(include_fiat=include_fiat)
    if checkout:
        commit = json.loads(files["NeoLemmix/manifest.json"])["commit"]
        if (subprocess.check_output(["git", "-C", checkout, "rev-parse", "HEAD"], text=True).strip() != commit
                or subprocess.check_output(["git", "-C", checkout, "status", "--porcelain", "--",
                                            "data/external", "License.txt"])):
            raise ValueError("Use a clean NeoLemmix CE checkout at " + commit)
    if include_fiat:
        from neo_starter import verify_starter
        verify_starter(files, require_community=True)
        if root.exists() and any(p.is_file() and p.relative_to(resources).as_posix() not in files
                                 for p in root.rglob("*") if p.name != ".DS_Store"):
            raise ValueError("The NeoLemmix destination contains extra files. Use a clean build folder.")
    for name, data in files.items():
        target = resources / name
        target.parent.mkdir(parents=True, exist_ok=True)
        if not target.is_file() or target.read_bytes() != data:
            target.write_bytes(data)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("resources", type=Path)
    parser.add_argument("--ce-only", action="store_true")
    parser.add_argument("--checkout", type=Path)
    args = parser.parse_args()
    stage(args.resources, include_fiat=not args.ce_only, checkout=args.checkout)
