"""Verify the Vision Pro build cannot accept a starter-only Store profile."""

import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest

ROOT = Path(__file__).resolve().parents[2]
COPIER = ROOT / "Apps/UltimateLemmixSupport/copy_resources.py"


class VisionStoreCatalogueTests(unittest.TestCase):
    def test_starter_profile_is_rejected_even_without_release_build_flags(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "profile"
            destination = root / "UltimateLemmixVision.app"
            path = "Ports/ultimate_lemmix_starter/LEVEL000.DAT"
            data = bytes(2048)
            (source / path).parent.mkdir(parents=True)
            (source / path).write_bytes(data)
            (source / "ultimate-lemmix-mobile-resources.json").write_text(json.dumps({
                "kind": "ultimate-lemmix-full-game-mobile-resources",
                "schemaVersion": 1,
                "files": [{"path": path, "sha256": hashlib.sha256(data).hexdigest(), "bytes": len(data)}],
            }))
            result = subprocess.run(
                [sys.executable, str(COPIER), "--source", str(source), "--destination",
                 str(destination), "--scope", "app"],
                capture_output=True, text=True,
                env={**os.environ, "ULTIMATE_LEMMIX_RELEASE_CHECKS": "0", "CODE_SIGNING_ALLOWED": "NO"},
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("The Store requires the full approved catalogue", result.stderr)
            self.assertFalse(destination.exists())
