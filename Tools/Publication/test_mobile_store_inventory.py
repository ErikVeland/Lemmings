import hashlib
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from mobile_store import verify_trusted_base_inventory


class TrustedBaseInventoryTests(unittest.TestCase):
    def test_rejects_stale_version_history_even_when_inventory_file_is_pinned(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            name = "ultimate-lemmix-data-inventory.json"
            def row(path, data):
                return {"path": path, "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()}
            def check(history, duplicate=False):
                entry = row("About/VersionHistory.md", history)
                raw = json.dumps({"schemaVersion": 1, "kind": "ultimate-lemmix-trusted-base-data",
                                  "files": [entry] * (2 if duplicate else 1)}).encode()
                (root / name).write_bytes(raw)
                verify_trusted_base_inventory(root, [row("About/VersionHistory.md", b"new"), row(name, raw)])
            with self.assertRaisesRegex(ValueError, "Trusted base inventory differs: About/VersionHistory.md"):
                check(b"old")
            with self.assertRaisesRegex(ValueError, "duplicate resource paths"):
                check(b"new", duplicate=True)
            check(b"new")


if __name__ == "__main__":
    unittest.main()
