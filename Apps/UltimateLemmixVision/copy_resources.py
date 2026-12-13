#!/usr/bin/env python3
"""Copy the pinned Lix interface and music into the independent Vision app."""

import hashlib
import io
import json
import math
from pathlib import Path
import random
import struct
import sys
import wave

REVISION = "f1e805048fe439a4a0e9cc650c613713ababac8b"
IMAGE_ROOT = "AlternativeAssets/Lix/"
MUSIC_PATH = "Music/Lix/minim-mobius/meadow-sunrise.mp3"
NOTICE_PATH = "Licences/Lix-copying.txt"
SHEETS = (
    "skillsinpanel.png", "gamebigbuttons/1.png", "gamesmallbuttons/1.png",
    "gamepause/1.png", "guinumpick/1.png", "checkbox/1.png", "rewindprevply/1.png", "lixrecol.png",
)
BLOCKED = {"MacArtwork", "AmigaArtwork", "MacMusic", "Ports", "LevelPacks",
           "NeoLemmix", "Sounds", "Cursors", "MenuArtwork", "OriginalLemmings"}
EFFECTS = {
    "assign": (520, 690, 0.11, 0.06),
    "cut": (160, 72, 0.12, 0.72),
    "exit": (494, 698, 0.27, 0.08),
    "hatch": (250, 114, 0.21, 0.31),
    "hazard": (190, 65, 0.30, 0.42),
    "place": (220, 140, 0.12, 0.22),
}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def synthesize(effect):
    start, end, length, noise = EFFECTS[effect]
    rng = random.Random(effect)
    rate = 22050
    frames = bytearray()
    for index in range(round(length * rate)):
        time = index / rate
        phase = 2 * math.pi * (start * time + (end - start) * time * time / (2 * length))
        envelope = min(1, time * 260) * max(0, 1 - time / length) ** 2.6
        tone = 0.76 * math.sin(phase) + 0.24 * math.sin(phase * 2.01)
        sample = envelope * (tone * (1 - noise) + rng.uniform(-noise, noise))
        frames.extend(struct.pack("<h", round(16300 * sample)))
    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as audio:
        audio.setparams((1, 2, rate, 0, "NONE", "not compressed"))
        audio.writeframes(frames)
    return buffer.getvalue()


def copy_profile(source, destination):
    image_manifest = json.loads((source / "Provenance/lix-preparation-manifest.json").read_bytes())
    music_manifest = json.loads((source / "Provenance/music-preparation-manifest.json").read_bytes())
    if (image_manifest["revision"] != REVISION or music_manifest["source"]["commit"] != REVISION
            or image_manifest["licence"]["spdx"] != "CC0-1.0" or music_manifest["licence"] != "CC0-1.0"):
        raise ValueError("The Lix resource source does not match the pinned profile.")
    images = {row["path"]: row["sha256"] for row in image_manifest["files"]}
    tracks = {entry["playback"]["path"]: entry["playback"]["sha256"] for entry in music_manifest["tracks"]}
    selected = {IMAGE_ROOT + name: images[name] for name in
                ("licences/copying.txt", *["assets/data/images/" + sheet for sheet in SHEETS])}
    selected[MUSIC_PATH] = tracks[MUSIC_PATH]
    selected[NOTICE_PATH] = image_manifest["licence"]["sha256"]
    inventory = []
    payloads = {}
    for name, digest in sorted(selected.items()):
        path = source / name
        if path.resolve() != source.resolve() / name:
            raise ValueError(f"The asset must be a regular file. {name}")
        data = path.read_bytes()
        if sha(data) != digest:
            raise ValueError(f"The asset does not match its published checksum. {name}")
        payloads[name] = data
        inventory.append({"path": name, "bytes": len(data), "sha256": digest})
    for path in destination.rglob("*"):
        if path.is_symlink() or path.name in BLOCKED:
            raise ValueError(f"The product contains an excluded resource. {path.name}")
        relative = path.relative_to(destination).as_posix()
        if path.is_file() and relative.split("/")[0] in {"AlternativeAssets", "Music", "Licences"} and relative not in payloads:
            raise ValueError(f"The product contains an unlisted asset. {relative}")
        if path.suffix.lower() in {".wav", ".aif", ".ogg", ".mp3", ".m4a"} and relative not in payloads:
            if relative not in {f"wildwoods-{name}.wav" for name in EFFECTS}:
                raise ValueError(f"The product contains an unlisted recording. {relative}")
    for name, data in payloads.items():
        target = destination / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
    for effect in EFFECTS:
        (destination / f"wildwoods-{effect}.wav").write_bytes(synthesize(effect))
    manifest = {"schemaVersion": 1, "kind": "ultimate-lemmix-trusted-base-data", "files": inventory}
    (destination / "ultimate-lemmix-data-inventory.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(f"Verified {len(inventory)} public resources. Original game directories are absent.")


if __name__ == "__main__":
    copy_profile(Path(sys.argv[1]), Path(sys.argv[2]))
