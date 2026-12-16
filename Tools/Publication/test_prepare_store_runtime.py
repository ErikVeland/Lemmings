import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import prepare_store_runtime as runtime
import ios_source_gate as gate


class StoreWorkflowTests(unittest.TestCase):
    def test_only_the_selected_checkout_runs_the_ui_runner(self):
        # Both checkouts use the same file lock. A second runner cannot acquire it.
        workflow = (runtime.ROOT / ".github/workflows/ios-1.3.yml").read_text()
        launches = [line.strip() for line in workflow.splitlines() if "ios_source_gate.py ui " in line]
        self.assertEqual(len(launches), 2)
        for invocation in launches:
            self.assertTrue(invocation.startswith("python3 Tools/Publication/ios_source_gate.py ui "))
        self.assertIn("cp candidate/Tools/UITestRunner/run.py product/Tools/UITestRunner/", workflow)
        self.assertIn("prepare_store_runtime.py", workflow)
        for store in (False, True):
            edition = "ultimate-lemmix" if store else "ultimate-lemmings"
            profile = gate.load_manifest(gate.ROOT)["editions"][edition]["platforms"]["ios"]
            args = ["gate", "ui", "--device", "phone", "--result-bundle", "case.xcresult"]
            if store:
                args.append("--store")
            with self.subTest(edition=edition), patch.object(sys, "argv", args), \
                 patch.object(gate, "project_for", return_value=(edition, profile)), \
                 patch.object(gate, "preflight_runtime", return_value=Path("/runtime.zip")), \
                 patch.object(gate, "prepare_fixture"), patch.dict(gate.os.environ), \
                 patch.object(gate.subprocess, "run") as run:
                run.return_value.returncode = 7
                self.assertEqual(gate.main(), 7)
                run.assert_called_once()
                command = run.call_args.args[0]
                self.assertEqual(command[:3], [sys.executable, "Tools/UITestRunner/run.py", "xcodebuild"])
                self.assertEqual(run.call_args.kwargs["cwd"], gate.ROOT)
                env = run.call_args.kwargs["env"]
                self.assertEqual(env["LEMMINGS_TEST_WINDOWS"], "offscreen")
                self.assertEqual(env["LEMMINGS_TEST_AUDIO"], "muted")


class StoreRuntimeTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        self.destination = root / "output/FanRuntime.zip"
        self.inventory = root / "files.json"
        self.inventory.write_text(json.dumps({
            "NeoLemmix/styles/example": ["sprite.png"],
            "FanRuntime/game": ["art.dat"],
        }))
        self.game = root / "game.zip"
        with zipfile.ZipFile(self.game, "w") as archive:
            archive.writestr(runtime.neo_community.V2_ROOT + "Ports/game/art.dat", b"art")
            archive.writestr(runtime.neo_community.V2_ROOT + "Ports/game/extra.dat", b"unused")
        for change in (
                patch.object(runtime, "INVENTORY", self.inventory),
                patch.object(runtime.neo_community, "game_archive", return_value=self.game),
                patch.object(runtime.neo_community, "character_files",
                             return_value={"NeoLemmix/styles/example/sprite.png": b"sprite"})):
            change.start()
            self.addCleanup(change.stop)

    def test_rebuild_uses_only_the_selected_files_in_stable_order(self):
        expected = self.game.with_name("expected.zip")
        with zipfile.ZipFile(expected, "w") as archive:
            for name, data in (("FanRuntime/game/art.dat", b"art"),
                               ("NeoLemmix/styles/example/sprite.png", b"sprite")):
                archive.writestr(zipfile.ZipInfo(name), data, compress_type=zipfile.ZIP_DEFLATED,
                                 compresslevel=6)
        with patch.object(runtime, "FAN_RUNTIME_SHA256", runtime.digest(expected)):
            runtime.prepare(self.destination)
        self.assertEqual(self.destination.read_bytes(), expected.read_bytes())

    def test_digest_failure_preserves_the_existing_runtime(self):
        self.destination.parent.mkdir()
        self.destination.write_bytes(b"previous")
        with self.assertRaisesRegex(ValueError, "SHA-256"):
            runtime.prepare(self.destination)
        self.assertEqual(self.destination.read_bytes(), b"previous")
        self.assertEqual(list(self.destination.parent.iterdir()), [self.destination])

    def test_missing_source_member_cannot_produce_a_partial_zip(self):
        self.inventory.write_text('{"FanRuntime/game":["missing.dat"]}')
        with self.assertRaises(KeyError):
            runtime.prepare(self.destination)
        self.assertFalse(self.destination.exists())
