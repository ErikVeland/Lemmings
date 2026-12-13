"""Stage the pinned Fiat Lem! level data in a NeoLemmix resource tree."""

import hashlib
import io
from pathlib import Path
import sys
import zipfile

ROOT = Path(__file__).resolve().parents[2]
ARCHIVE = ROOT / "Resources/CommunityPacks/fiat-lem.zip"
SHA256 = "b85f7d7801898365196d0102b075779446daa3371e0e912563e5e57d13e96883"
PREFIX = "NeoLemmix/levels/Fiat Lem!/"


def community_files():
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


def stage(resources):
    for name, data in community_files().items():
        target = resources / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)


if __name__ == "__main__":
    stage(Path(sys.argv[1]))
