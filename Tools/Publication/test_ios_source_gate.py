import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

import ios_source_gate as gate


class IOSSourceGateTests(unittest.TestCase):
    def test_every_stage_uses_the_edition_project_and_targets(self):
        manifest = gate.load_manifest(gate.ROOT)
        for edition, entry in manifest["editions"].items():
            profile = entry["platforms"]["ios"]
            for stage in ("debug", "release", "device", "ui"):
                with self.subTest(edition=edition, stage=stage):
                    command = gate.build_command(edition, profile, stage, Path("/fixture"), "chosen-device", "run.xcresult")
                    self.assertEqual(command[command.index("-project") + 1], profile["project"])
                    self.assertTrue((gate.ROOT / profile["project"] / "project.pbxproj").is_file())
                    self.assertIn("CODE_SIGNING_ALLOWED=NO", command)
                    self.assertEqual("-xcconfig" in command, edition == "ultimate-lemmix")
                    target = profile["appTarget"]
                    if stage == "ui":
                        self.assertEqual(command[command.index("-scheme") + 1], profile["scheme"])
                        self.assertIn("-only-testing:" + target + "UITests/MobileCoreIOSSmokeTests", command)
                    else:
                        self.assertEqual(command[command.index("-target") + 1], target + ("UITests" if stage == "debug" else ""))

    def test_store_job_rejects_the_wrong_marker_before_building(self):
        edition, _ = gate.project_for(gate.ROOT)
        other = "ultimate-lemmix" if edition == "ultimate-lemmings" else "ultimate-lemmings"
        with self.assertRaisesRegex(ValueError, "product"):
            gate.project_for(gate.ROOT, expected=other)

    def test_store_result_requires_every_named_test_to_pass(self):
        required = gate.STORE_CASES
        self.assertIn("LaunchTests/testFirstPlayerStartsLevelAndReturnsHomeOnRelaunch", required)
        self.assertIn("LaunchTests/testHomeAndAboutOpenTheSameSupportPage", required)
        self.assertIn("MobileCoreIOSSmokeTests/testGameDataOffersSeparateImportRoutes", required)
        self.assertIn("MobileCoreIOSSmokeTests/testLemmings3AccessibleAssignmentOpensNativeDirectionPicker", required)
        profile = gate.load_manifest(gate.ROOT)["editions"]["ultimate-lemmix"]["platforms"]["ios"]
        command = gate.build_command("ultimate-lemmix", profile, "ui", Path("/input"), "device", "run.xcresult", store=True)
        self.assertEqual([arg for arg in command if arg.startswith("-only-testing:")],
                         ["-only-testing:" + profile["appTarget"] + "UITests/" + name for name in required])
        self.assertIn("ULTIMATE_LEMMIX_RESOURCES_DIR=/input", command)
        with patch.dict(os.environ, ULTIMATE_LEMMIX_FAN_RUNTIME="/runner/FanRuntime.zip"):
            configured = gate.build_command("ultimate-lemmix", profile, "debug", Path("/input"), store=True)
        self.assertIn("ULTIMATE_LEMMIX_FAN_RUNTIME=/runner/FanRuntime.zip", configured)
        cases = [{"nodeType": "Test Case", "nodeIdentifier": method + "()", "result": "Passed"} for method in required]
        def result(children):
            return {"testNodes": [{"children": [{"children": children}]}]}
        gate.verify_store_results(result(cases))
        for incomplete in ([], cases[:-1], cases + [dict(cases[0], result="Failed")],
                           cases[:-1] + [dict(cases[-1], result="Skipped")]):
            with self.assertRaises(ValueError):
                gate.verify_store_results(result(incomplete))

    def test_store_gate_rejects_empty_or_synthetic_catalogues(self):
        for files in ({}, {"Ports/ultimate_lemmix_starter/level.lvl": b"legacy"}, {"NeoLemmix/fake": b"wrong"}):
            with self.assertRaises(ValueError):
                gate.verify_store_starter(files)

    def test_candidate_inventory_requires_both_checks_on_the_staged_files(self):
        neo, starter, sequels = Mock(), Mock(), Mock()
        level = "NeoLemmix/levels/test.nxlv"
        pack = "SequelFanPacks/test.zip"

        def stage(directory, name):
            (directory / name).parent.mkdir(parents=True)
            (directory / name).write_bytes(b"staged")

        neo.stage.side_effect = lambda directory: stage(directory, level)
        sequels.stage.side_effect = lambda directory: stage(directory, pack)
        with tempfile.TemporaryDirectory() as directory, patch.dict(
                sys.modules, neo_community=neo, neo_starter=starter, sequel_packs=sequels), patch("sys.stdout"):
            gate.check_candidate_inventory(Path(directory))
        files = {level: b"staged", pack: b"staged"}
        starter.verify_starter.assert_called_once_with(files, require_community=True)
        sequels.verify_packaged.assert_called_once_with(files)

    def test_missing_store_runtime_reports_one_setup_error_before_xcode(self):
        with tempfile.TemporaryDirectory() as folder, patch.dict(os.environ, ULTIMATE_LEMMIX_FAN_RUNTIME=folder), \
             patch.object(gate, "project_for", return_value=("ultimate-lemmix", {})), \
             patch.object(gate, "prepare_fixture") as prepare, patch("sys.argv", ["gate", "debug", "--store"]), \
             patch("sys.stderr") as errors:
            with self.assertRaises(SystemExit) as stop:
                gate.main()
            self.assertEqual(stop.exception.code, 2)
            prepare.assert_not_called()
            message = "".join(call.args[0] for call in errors.write.call_args_list)
            self.assertIn("ULTIMATE_LEMMIX_FAN_RUNTIME", message)
            self.assertEqual(len(message.splitlines()), 1)

    def test_source_fixture_is_verified_and_restricted_to_unsigned_ios_checks(self):
        copier = gate.ROOT / "Apps/UltimateLemmixSupport/copy_resources.py"
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            fixture = root / "input"
            fixture.mkdir()
            gate.prepare_fixture(fixture)
            manifest = json.loads((fixture / "ultimate-lemmix-mobile-resources.json").read_text())
            self.assertTrue(all(row["path"].startswith(("Ports/ultimate_lemmix_starter/", "Localization.bundle/", "About/", "LoadingIntros/")) for row in manifest["files"]))
            about_files = {"About/Heritage.md", "About/Contributors.md", "About/VersionHistory.md"}
            self.assertEqual({row["path"] for row in manifest["files"] if row["path"].startswith("About/")}, about_files)
            self.assertEqual((fixture / "About/Heritage.md").read_bytes(), (gate.ROOT / "Resources/About/Heritage.md").read_bytes())
            self.assertEqual((fixture / "About/Contributors.md").read_bytes(), (gate.ROOT / "Tools/Telemetry/contributors.md").read_bytes())
            publication = json.loads((gate.ROOT / "Resources/Publishing/ultimate-lemmix.json").read_text())
            history = (fixture / "About/VersionHistory.md").read_text()
            version = publication["version"]
            build = publication["platforms"]["macos"]["build"]
            current = gate.ROOT / f"Documentation/ReleaseNotes-UltimateLemmix-{version}-build{build}.md"
            self.assertTrue(current.is_file())

            def meaningful_lines(text):
                return [line.strip() for line in text.splitlines() if line.strip()]

            def sections(text):
                return [section.strip() for section in re.split(r"(?m)(?=^# Ultimate Lemmix )", text)
                        if section.strip()]

            # The historical Store product used by main's mixed-product job
            # predates the separate About archive. Never require an entry
            # which the selected product does not contain. For any product
            # which does contain it, verify every eligible authored entry.
            published_lines = [line for line in meaningful_lines(current.read_text())
                               if not line.startswith(("Build:", "Release base:", "Release commit:", "Platform builds:"))]
            self.assertEqual(published_lines[0], f"# Ultimate Lemmix {version}")
            expected = [published_lines]
            archive = gate.ROOT / "Resources/About/UltimateLemmixHistory.md"
            if archive.is_file():
                def version_key(value):
                    return tuple(map(int, value.split(".")))
                prefix = "# Ultimate Lemmix "
                for section in sections(archive.read_text()):
                    lines = meaningful_lines(section)
                    self.assertTrue(lines[0].startswith(prefix))
                    if version_key(lines[0].removeprefix(prefix)) < version_key(version):
                        expected.append(lines)
            self.assertEqual([meaningful_lines(section) for section in sections(history)], expected)
            self.assertNotIn(" · Build ", history)
            self.assertNotIn("\nPlatform builds:", history)
            allowed = {**os.environ, "IOS_SOURCE_GATE_ONLY": "1", "CODE_SIGNING_ALLOWED": "NO", "ULTIMATE_LEMMIX_RELEASE_CHECKS": "0"}
            def copy(bundle, scope, **env):
                return subprocess.run([sys.executable, str(copier), "--source", str(fixture), "--destination", str(root / bundle),
                                       "--scope", scope], capture_output=True, env={**allowed, **env})
            for env in ({"CODE_SIGNING_ALLOWED": "YES"}, {"IOS_SOURCE_GATE_ONLY": "0"}, {"ULTIMATE_LEMMIX_RELEASE_CHECKS": "1"}):
                self.assertNotEqual(copy("UltimateLemmixIOS.app", "app", **env).returncode, 0)
            self.assertNotEqual(copy("UltimateLemmixTVOS.app", "app").returncode, 0)
            for bundle, scope in (("UltimateLemmixIOS.app", "app"), ("DeskClockWidget.appex", "widget")):
                result = copy(bundle, scope)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertTrue((root / bundle / "ultimate-lemmix-resource-receipt.json").exists())
            level = "Ports/ultimate_lemmix_starter/LEVEL000.DAT"
            self.assertEqual((fixture / level).read_bytes(), (root / "UltimateLemmixIOS.app" / level).read_bytes())
            for name in about_files:
                self.assertEqual((fixture / name).read_bytes(), (root / "UltimateLemmixIOS.app" / name).read_bytes())
            self.assertFalse((root / "DeskClockWidget.appex/About").exists())
            contributors = fixture / "About/Contributors.md"
            original = contributors.read_bytes()
            contributors.write_bytes(b"changed")
            self.assertNotEqual(copy("UltimateLemmixIOS.app", "app").returncode, 0)
            contributors.write_bytes(original)
            (fixture / level).write_bytes(b"changed")
            self.assertNotEqual(copy("UltimateLemmixIOS.app", "app").returncode, 0)
