import json
from pathlib import Path
import plistlib
import tempfile
import unittest

from check import check_release


class ReleaseMetadataTests(unittest.TestCase):
    def test_active_replay_evidence_and_new_media_destinations(self):
        root = Path(__file__).resolve().parents[2]
        for name in ("candidate-solutions", "fan-evidence", "scenarios", "native-replay-validation"):
            path = root / "Artifacts/LearningJourney" / (name + ".json")
            self.assertGreater(path.stat().st_size, 0)
        self.assertIn("/Artifacts/StoreMedia/", (root / ".gitignore").read_text().splitlines())
        layout = (root / "Documentation/RepositoryLayout.md").read_text()
        self.assertIn("--latest=false", layout)
        self.assertIn("ErikVeland/Lemmings", layout)

    def test_only_the_marked_product_controls_the_welcome_and_notes(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            welcome = root / "Sources/LemmingsLocal/ReleaseWelcome.swift"
            welcome.parent.mkdir(parents=True)
            welcome.write_text('static let notesVersion = "1"\nstatic let lemmixNotesVersion = "2"\n')
            manifests = root / "Resources/Publishing"
            manifests.mkdir(parents=True)
            (root / "Documentation").mkdir()
            paths = {}
            for build, (product, prefix) in enumerate([("ultimate-lemmings", ""), ("ultimate-lemmix", "UltimateLemmix-")], 1):
                plist = f"{product}.plist"
                (root / plist).write_bytes(plistlib.dumps({"CFBundleShortVersionString": str(build),
                                                          "CFBundleVersion": str(build), "CFBundleIdentifier": product}))
                mac = {"infoPlist": plist, "build": build, "bundleIdentifier": product}
                path = manifests / f"{product}.json"
                paths[product] = str(path.relative_to(root))
                path.write_text(json.dumps({"version": str(build), "platforms": {"macos": mac}}))
                (root / f"Documentation/ReleaseNotes-{prefix}{build}-build{build}.md").write_text(f"Build: {build}\n")
            (manifests / "editions.json").write_text(json.dumps({"editions": paths}))
            def select(product):
                (root / "Product.json").write_text(json.dumps({"product": product}))
                return check_release(root)
            for product in paths:
                self.assertEqual(select(product), [])
            welcome.write_text('static let notesVersion = "1"\nstatic let lemmixNotesVersion = "9"\n')
            self.assertEqual(select("ultimate-lemmings"), [])
            self.assertTrue(select("ultimate-lemmix"))
            self.assertTrue(select("unknown"))
