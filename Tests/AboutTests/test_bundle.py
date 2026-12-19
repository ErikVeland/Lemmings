"""The installed version's history must exist before the update feed is published."""
import importlib.util
import json
from pathlib import Path
import plistlib
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("bundle_about", ROOT / "Scripts/bundle-about.py")
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class AboutBundleTests(unittest.TestCase):
    def test_installed_notes_precede_the_feed_and_do_not_repeat(self):
        for published in (False, True):
            with self.subTest(published=published), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                for folder in ("Resources/About", "Documentation", "Tools/Telemetry"):
                    (root / folder).mkdir(parents=True)
                (root / "Resources/Info.plist").write_bytes(plistlib.dumps({
                    "CFBundleShortVersionString": "2.0.7", "CFBundleVersion": "91"}))
                (root / "Documentation/ReleaseNotes-2.0.7-build91.md").write_text(
                    "# Ultimate Lemmings 2.0.7\n\nBuild: 91\nRelease base: v2.0.6\nPlatform builds: Mac 91\n\n"
                    "## Changes\n\n- First improvement\n- Second improvement\n")
                (root / "Tools/Telemetry/contributors.md").write_text("# Supporters\n\nA supporter\n")
                (root / "Resources/About/Heritage.md").write_text("# Original creators\n\nOffline heritage credits\n")
                def entry(version, build):
                    return (f"<item><sparkle:shortVersionString>{version}</sparkle:shortVersionString>"
                            f"<sparkle:version>{build}</sparkle:version>"
                            "<description><![CDATA[<head><style>hidden</style></head><p>Release base: private</p>"
                            "<h3>Earlier changes</h3><ul><li>One</li><li>Two</li></ul>]]>"
                            "</description></item>")
                (root / "appcast.xml").write_text(
                    '<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel>'
                    + (entry("2.0.7", "91") if published else "") + entry("2.0.6", "90")
                    + entry("2.0.6", "89") + entry("2.0.6", "89") + '</channel></rss>')
                destination = root / "About"
                MODULE.bundle(destination, root)
                history = (destination / "VersionHistory.md").read_text()
                self.assertTrue(history.startswith("# 2.0.7 · Build 91\n"))
                self.assertEqual(history.count("# 2.0.7 · Build 91"), 1)
                self.assertNotIn("Release base:", history)
                self.assertNotIn("\nBuild:", history)
                self.assertNotIn("Platform builds:", history)
                self.assertIn("## Changes\n\n- First improvement\n- Second improvement", history)
                self.assertEqual([line for line in history.splitlines() if line.startswith("# ")],
                                 ["# 2.0.7 · Build 91", "# 2.0.6 · Build 90", "# 2.0.6 · Build 89"])
                self.assertEqual(history.count("### Earlier changes\n\n- One\n- Two"), 2)
                self.assertNotIn("hidden", history)
                self.assertEqual((destination / "Contributors.md").read_text(), "# Supporters\n\nA supporter\n")
                self.assertEqual((destination / "Heritage.md").read_text(), "# Original creators\n\nOffline heritage credits\n")

    def test_lemmix_bundles_each_version_through_the_installed_version(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            for folder in ("Resources/Publishing", "Documentation"):
                (root / folder).mkdir(parents=True)
            (root / "Resources/About").symlink_to(ROOT / "Resources/About")
            (root / "Tools").symlink_to(ROOT / "Tools")
            for version in ("3.2.1", "3.3"):
                profile = {"version": version, "platforms": {"macos": {"build": 222}}}
                (root / "Resources/Publishing/ultimate-lemmix.json").write_text(json.dumps(profile))
                (root / f"Documentation/ReleaseNotes-UltimateLemmix-{version}-build222.md").write_text(
                    f"# Ultimate Lemmix {version}\n\nBuild: 222\n\nInstalled notes.\n")
                MODULE.bundle(root / "About", root, lemmix=True)
                history = (root / "About/VersionHistory.md").read_text()
                self.assertTrue(history.startswith(f"# Ultimate Lemmix {version}\n\nInstalled notes."))
                versions = [line.removeprefix("# Ultimate Lemmix ") for line in history.splitlines() if line.startswith("# ")]
                self.assertEqual(versions, sorted(set(versions), key=lambda v: tuple(map(int, v.split("."))), reverse=True))
                self.assertEqual(len(versions), 17 if version == "3.3" else 16)
                self.assertEqual(versions[-1], "2.4.2")
                self.assertNotIn("Build:", history)
                self.assertNotIn("Release base:", history)


if __name__ == "__main__":
    unittest.main()
