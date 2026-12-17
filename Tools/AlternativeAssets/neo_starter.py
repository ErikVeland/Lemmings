"""Check the exact NeoLemmix inventory in prepared and packaged resources."""

import hashlib
import json

STARTER_DIRECTORY = "NeoLemmix"
LEGACY_STARTER = "c6da61ae676225440f1aa70a82e1513bc7486379afd3eb2e650858a83161a05b"
CE_ONLY = "fa92120b052b2a3e57375ea5741bb2016917e8974c09a35cc71faca2be432033"
RELEASE = "788a7df1ad0e4e6579e88b16d7cc472f9844c7ffdd8497b76570a8ab931f8b3d"


def verify_starter(files, *, require_community=False):
    """Only the old build input may omit the complete release catalogue."""
    prefix = STARTER_DIRECTORY + "/"
    rows = sorted((path.removeprefix(prefix), hashlib.sha256(data).hexdigest())
                  for path, data in files.items() if path.startswith(prefix))
    digest = hashlib.sha256(json.dumps(rows, separators=(",", ":")).encode()).hexdigest()
    if digest == RELEASE or (not require_community and digest in (LEGACY_STARTER, CE_ONLY)):
        return
    if not require_community:
        from neo_community import PREFIX, fiat_files
        if {p: b for p, b in files.items() if p.startswith(PREFIX)} == fiat_files():
            verify_starter({p: b for p, b in files.items() if not p.startswith(PREFIX)})
            return
    raise ValueError("Check the NeoLemmix inventory. Releases require all 874 levels and their graphics.")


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
