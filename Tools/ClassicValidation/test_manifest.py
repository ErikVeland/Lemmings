import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


class ManifestTests(unittest.TestCase):
    def test_separate_fixtures_and_packaged_exclusions_are_checked_for_drift(self):
        project = Path(__file__).resolve().parents[2]
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            resources, fixtures, output = root / "resources", root / "fixtures", root / "output"
            for name in ("Ports", "LevelPacks", "Progression"):
                (resources / name).mkdir(parents=True)
            for name in ("ClassicDOSCompletionTests", "ClassicFamilyCompletionTests"):
                (fixtures / "Tests" / name / "Fixtures").mkdir(parents=True)
            replay = fixtures / "Artifacts/ClassicProgression/verified-fan-replays/route.json"
            historical = fixtures / "Documentation/ReleaseReadiness/2.0-build83" / (
                "classic-fan-fingerprinted-audit-2026-10-16/fingerprinted-winning-replays.jsonl")
            exclusions = resources / "Progression/bundled-playable-exclusions.json"
            for path in (replay, historical, exclusions):
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text("{}")
            command = [sys.executable, Path(__file__).with_name("manifest.py"), project, resources, fixtures, output]
            subprocess.run(command, check=True)
            recorded = json.loads((output / "inputs.json").read_text())["files"]
            for path in (project / "Tools/ClassicSolver/StandaloneProgressSupport.swift",
                         project / "Sources/LemmingsLocal/GameAssetCache.swift", replay, historical, exclusions):
                self.assertIn(str(path), recorded.keys(), str(path))
            subprocess.run(command + ["--check"], check=True)
            replay.write_text("changed")
            historical.unlink()
            exclusions.write_text("changed")
            self.assertEqual(subprocess.run(command + ["--check"]).returncode, 1)
            changed = json.loads((output / "input-drift.json").read_text())["changed"]
            self.assertCountEqual(changed, [str(replay), str(historical), str(exclusions)])
