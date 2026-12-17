"""Stage the 17 fan packs from the verified v2 game data download."""

import hashlib
import json
from pathlib import Path
import sys

FOLDER = "SequelFanPacks"
SOURCE = Path(__file__).resolve().parents[2] / "Resources/CommunityPacks" / FOLDER
INDEX_SHA256 = "3667d58d1205b0a21640d883772e449977a56a70668709803413155075bcf216"


def files():
    index = (SOURCE / "catalogue.json").read_bytes()
    if hashlib.sha256(index).hexdigest() != INDEX_SHA256:
        raise ValueError("The sequel fan catalogue has changed.")
    result = {FOLDER + "/catalogue.json": index}
    counts = {"lemmings2": 0, "lemmings3": 0}
    for pack in json.loads(index)["packs"]:
        name = pack["file"]
        data = (SOURCE / name).read_bytes()
        if hashlib.sha256(data).hexdigest() != pack["sha256"]:
            raise ValueError("The sequel fan pack has changed. Check " + name)
        result[FOLDER + "/" + name] = data
        counts[pack["engine"]] += pack["levelCount"]
    if len(result) != 18 or counts != {"lemmings2": 408, "lemmings3": 125}:
        raise ValueError("Expected 408 Tribes and 125 Chronicles fan levels in 17 packs.")
    return result


def verify_packaged(resources):
    if {k: v for k, v in resources.items() if k.startswith(FOLDER + "/")} != files():
        raise ValueError("The packaged sequel fan levels differ from the release catalogue.")


def stage(resources):
    folder = resources / FOLDER
    if folder.is_symlink():
        raise ValueError("The sequel fan folder must not be a link.")
    payloads = files()
    folder.mkdir(parents=True, exist_ok=True)
    for path in folder.iterdir():
        if path.is_symlink() or not path.is_file() or FOLDER + "/" + path.name not in payloads:
            raise ValueError("Unexpected sequel fan resource. Check " + path.name)
    for name, data in payloads.items():
        (resources / name).write_bytes(data)


if __name__ == "__main__":
    stage(Path(sys.argv[1]))
