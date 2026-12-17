"""Run the Store fixture check only in the provisioned Lemmix checkout."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import ios_source_gate as gate


class StoreIntegrationTests(unittest.TestCase):
    def test_store_gate_uses_the_pinned_catalogue_in_the_lemmix_checkout(self):
        gate.project_for(gate.ROOT, expected="ultimate-lemmix")
        runtime = gate.preflight_runtime(gate.ROOT)
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            fixture = root / "input"
            fixture.mkdir()
            with patch.dict(os.environ, ULTIMATE_LEMMIX_FAN_RUNTIME=str(runtime)):
                gate.prepare_fixture(fixture, store=True)
            names = {row["path"] for row in json.loads((fixture / "ultimate-lemmix-mobile-resources.json").read_text())["files"]}
            self.assertFalse(any(name.startswith("Ports/") for name in names))
            self.assertTrue(any(name.startswith("NeoLemmix/levels/") and name.endswith(".nxlv") for name in names))
            self.assertTrue(any(name.startswith("FanRuntime/") for name in names))
            subprocess.run([sys.executable, str(gate.ROOT / "Apps/UltimateLemmixSupport/copy_resources.py"),
                            "--source", str(fixture), "--destination", str(root / "UltimateLemmixIOS.app"),
                            "--scope", "app"], check=True, env={**os.environ, "IOS_SOURCE_GATE_ONLY": "1",
                                "ULTIMATE_LEMMIX_FAN_RUNTIME": str(runtime),
                                "CODE_SIGNING_ALLOWED": "NO", "ULTIMATE_LEMMIX_RELEASE_CHECKS": "0"})
            gate.report_inventory(root / "UltimateLemmixIOS.app")
