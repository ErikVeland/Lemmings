"""Reuse the exact NeoLemmix starter resources from the Store resource profile."""

import hashlib
import json
from pathlib import Path

STARTER_DIRECTORY = "NeoLemmix"
PIN = "c6da61ae676225440f1aa70a82e1513bc7486379afd3eb2e650858a83161a05b"


def verify_starter(files):
    """Check the published pack and style inventory as a single pinned tree."""
    prefix = STARTER_DIRECTORY + "/"
    rows = sorted((path.removeprefix(prefix), hashlib.sha256(data).hexdigest())
                  for path, data in files.items() if path.startswith(prefix))
    digest = hashlib.sha256(json.dumps(rows, separators=(",", ":")).encode()).hexdigest()
    if digest != PIN:
        raise ValueError("NeoLemmix starter resources differ from the pinned Store resource profile.")


def starter_files(resource_root):
    root = resource_root / STARTER_DIRECTORY
    files = {}
    if root.is_symlink() or not root.is_dir():
        raise ValueError("The NeoLemmix starter resource folder is missing or linked.")
    for path in root.rglob("*"):
        if path.is_symlink():
            raise ValueError("The NeoLemmix starter resource folder contains a link.")
        if path.is_file():
            files[path.relative_to(resource_root).as_posix()] = path.read_bytes()
    verify_starter(files)
    return files
