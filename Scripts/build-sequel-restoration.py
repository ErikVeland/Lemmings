#!/usr/bin/env python3
"""Build the v2 immutable conversion ZIP. Never replace the pinned v1 archive."""
import argparse
import base64
import hashlib
import io
import json
from pathlib import Path
import re
import shutil
import subprocess
import zipfile

PREFIX = "Ultimate-Lemmix-Restoration-Game-Assets/"
OLD = "142b37b8b7ff42e818b46d7f72f676706e4c86c90e379fc819e36f91c7a55ca1"
STOCK = "c6383ae0eb2029910f7ad5ca754f04883fd87734ae6b71db79026f4653cbb4d4"
BROKEN = "0329fdfe891a698cda8c2883d45ef0ce8376cc0e0bc269c60f48e11890a48289"

def digest(data):
    return hashlib.sha256(data).hexdigest()

def byteshash(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()

def encode(obj):
    return json.dumps(obj, ensure_ascii=False, sort_keys=True, indent=2).encode() + b"\n"

def add(z, path, data):
    ent = zipfile.ZipInfo(path, date_time=(2026, 12, 9, 0, 0, 0))
    ent.external_attr = 0o100644 << 16
    z.writestr(ent, data, compress_type=zipfile.ZIP_DEFLATED)

def main():
    p = argparse.ArgumentParser(description=__doc__)
    for arg in ("original", "inputs", "indexer", "output"):
        p.add_argument(arg, type=Path)
    p.add_argument("--inventory", type=Path, required=True)
    a = p.parse_args()
    if a.output.exists() or byteshash(a.original) != OLD:
        raise SystemExit("Refusing to overwrite an archive or use an unpinned base")
    pattern = r'\.init\("([^"]+)", (nil|"[^"]+"), \.(lemmings[23]), topic: (\d+),(?: post: (\d+),)?\s+sourceHash: "([0-9a-f]{64})"'
    pinned = {}
    for title, author, engine, topic, post, sha in re.findall(pattern, a.inventory.read_text()):
        url = "https://www.lemmingsforums.net/index.php?" + (f"msg={post}" if post else f"topic={topic}.0")
        pinned[sha] = dict(title=title, creator=None if author == "nil" else author[1:-1], engine=engine, source=url)
    inputs = [f for f in a.inputs.iterdir() if f.is_file() and f.suffix in (".zip", ".dat")]
    if len(pinned) != 17 or len(inputs) != 17 or set(f.stem for f in inputs) != set(pinned):
        raise SystemExit("The full pinned 17-source inventory is required")
    all_entries = []
    payload = {}
    for f in sorted(inputs):
        sha = f.stem
        if byteshash(f) != sha:
            raise SystemExit(f"Source checksum mismatch: {f.name}")
        data = json.loads(subprocess.check_output([str(a.indexer), str(f),
            "400,990,995,996,997,998,999" if sha == STOCK else "",
            "l2levels/geoo/highland.dat" if sha == BROKEN else ""]))
        memory = io.BytesIO()
        with zipfile.ZipFile(memory, "w") as inner:
            for path, content in data["files"].items():
                add(inner, path, base64.b64decode(content, validate=True))
        file = f"{sha}.zip"
        data_sha = digest(memory.getvalue())
        payload[file] = memory.getvalue()
        all_entries.append(dict(file=file, sha256=data_sha, sourceSHA256=sha,
            id=data["id"], levelCount=data["levelCount"], **pinned[sha]))
    if len(set(e["id"] for e in all_entries)) != 17 or sum(e["levelCount"] for e in all_entries) != 533:
        raise SystemExit("Expected 17 distinct packs and 533 playable fan levels")
    index = encode(dict(schemaVersion=1, packs=all_entries))
    outtmp = a.output.with_suffix(".building")
    with zipfile.ZipFile(a.original) as original, zipfile.ZipFile(outtmp, "w", allowZip64=False) as out:
        for info in original.infolist():
            # Do not silently keep stale v1 metadata for an added resource family.
            with original.open(info) as src, out.open(info, "w") as dst:
                shutil.copyfileobj(src, dst)
        target = PREFIX + "Resources/SequelFanPacks/"
        for file, data in sorted(payload.items()):
            add(out, target + file, data)
        add(out, target + "catalogue.json", index)
        add(out, PREFIX + "Source/SequelFanPacks-v2.json", index)
    with zipfile.ZipFile(outtmp) as out, zipfile.ZipFile(a.original) as original:
        if any(out.getinfo(name).CRC != original.getinfo(name).CRC for name in original.namelist()) or out.testzip() is not None:
            raise SystemExit("Rebuilt archive failed base equivalence/integrity verification")
    outtmp.rename(a.output)
    print(json.dumps(dict(bytes=a.output.stat().st_size, sha256=byteshash(a.output),
        fanLevels={eng:sum(p["levelCount"] for p in all_entries if p["engine"] == eng)
                   for eng in ("lemmings2", "lemmings3")}, packs=len(all_entries)), indent=2))

if __name__ == "__main__":
    main()
