"""Reproduce the approved Store test archive from verified release inputs."""
import argparse
import json
from pathlib import Path
import sys
import tempfile
import zipfile

from publication import FAN_RUNTIME_SHA256, ROOT
from release_evidence import digest

sys.path.insert(0, str(ROOT / "Tools/AlternativeAssets"))
import neo_community


INVENTORY = Path(__file__).with_name("store-runtime-files.json")


def prepare(destination):
    inventory = json.loads(INVENTORY.read_text())
    names = sorted(f"{folder}/{leaf}" for folder, leaves in inventory.items() for leaf in leaves)
    characters = neo_community.character_files()
    source = neo_community.game_archive()
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=destination.parent) as temporary:
        candidate = Path(temporary) / "FanRuntime.zip"
        with zipfile.ZipFile(source) as assets, zipfile.ZipFile(candidate, "w") as output:
            for name in names:
                data = characters.get(name)
                if data is None:
                    path = name.replace("FanRuntime/", "Ports/", 1)
                    data = assets.read(neo_community.V2_ROOT + path)
                # The original archive uses sorted names and the ZIP epoch for every entry.
                output.writestr(zipfile.ZipInfo(name), data, compress_type=zipfile.ZIP_DEFLATED,
                                compresslevel=6)
        if digest(candidate) != FAN_RUNTIME_SHA256:
            raise ValueError("The reconstructed Store runtime failed SHA-256 verification.")
        candidate.replace(destination)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    try:
        prepare(args.destination)
    except (KeyError, OSError, ValueError, zipfile.BadZipFile) as error:
        parser.error(str(error))
    print(f"Verified Store runtime SHA-256 {FAN_RUNTIME_SHA256}")
