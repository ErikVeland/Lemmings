import json
from pathlib import Path
import plistlib
from tempfile import TemporaryDirectory
import unittest

from verify_vision_catalogue import BUNDLES, RECEIPT, row, verify_bundle


class VisionCatalogueTests(unittest.TestCase):
    def setUp(self):
        temporary = TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name) / "Game.app"
        self.root.mkdir()
        bundle_id, _ = BUNDLES["visionos"]
        (self.root / "Info.plist").write_bytes(plistlib.dumps({
            "CFBundleIdentifier": bundle_id, "CFBundleSupportedPlatforms": ["XROS"],
            "CFBundleShortVersionString": "1.1", "CFBundleVersion": "8",
        }))
        self.path = "NeoLemmix/levels/pack/puzzle.nxlv"
        self.file = self.root / self.path
        self.file.parent.mkdir(parents=True)
        self.file.write_bytes(b"approved puzzle")
        self.expected = {self.path: row(self.path, self.file.read_bytes())}
        self.write_receipt(list(self.expected.values()))

    def write_receipt(self, files):
        (self.root / RECEIPT).write_text(json.dumps({"schemaVersion": 1, "scope": "app", "files": files}))

    def test_approved_contents_and_receipt_pass(self):
        self.assertEqual(verify_bundle(self.root, self.expected, "visionos")["catalogueFiles"], 1)

    def test_incomplete_receipt_fails(self):
        self.write_receipt([])
        with self.assertRaisesRegex(ValueError, "1 missing"):
            verify_bundle(self.root, self.expected, "visionos")

    def test_correct_receipt_cannot_hide_changed_game_data(self):
        self.file.write_bytes(b"different level")
        with self.assertRaisesRegex(ValueError, "packaged catalogue does not match"):
            verify_bundle(self.root, self.expected, "visionos")

    def test_legacy_ports_profile_fails(self):
        (self.root / "Ports").mkdir()
        with self.assertRaisesRegex(ValueError, "legacy Ports"):
            verify_bundle(self.root, self.expected, "visionos")


if __name__ == "__main__":
    unittest.main()
