import os
import unittest
from unittest.mock import patch

import run


class UITestRunnerTests(unittest.TestCase):
    def test_simulator_driver_uses_the_test_settings_without_mac_injection(self):
        for platform in ("iOS", "tvOS"):
            with self.subTest(platform=platform), patch.dict(os.environ, {}, clear=True), \
                 patch.object(run.subprocess, "run") as compiler:
                environment = run.test_environment([
                    "/usr/bin/xcodebuild", "test", "-destination", f"platform={platform} Simulator,id=fixture"
                ])
                compiler.assert_not_called()
                self.assertNotIn("DYLD_INSERT_LIBRARIES", environment)
                self.assertEqual(environment["LEMMINGS_TEST_AUDIO"], "muted")
                self.assertEqual(environment["LEMMINGS_TEST_WINDOWS"], "offscreen")
                self.assertEqual(environment["SIMCTL_CHILD_LEMMINGS_TEST_AUDIO"], "muted")
                self.assertEqual(environment["SIMCTL_CHILD_LEMMINGS_TEST_WINDOWS"], "offscreen")

    def test_mac_test_keeps_window_placement_and_mute(self):
        with patch.dict(os.environ, {}, clear=True), patch.object(run.subprocess, "run"):
            environment = run.test_environment(["/path/to/tests"])
            self.assertTrue(environment["DYLD_INSERT_LIBRARIES"].endswith("/WindowPlacement.dylib"))
            self.assertEqual(environment["LEMMINGS_TEST_AUDIO"], "muted")
            self.assertEqual(environment["LEMMINGS_TEST_WINDOWS"], "offscreen")
