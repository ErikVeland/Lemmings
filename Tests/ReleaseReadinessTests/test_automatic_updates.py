import base64
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest
from xml.etree import ElementTree

ROOT = Path(__file__).resolve().parents[2]
import sys
sys.path.insert(0, str(ROOT / "Tools/ReleaseReadiness"))
from automatic_updates import published_release_for_checkout, validate_appcast, validate_info_plist, validate_repository


class AutomaticUpdateTests(unittest.TestCase):
    def test_game_mode_metadata_cannot_be_removed_or_disabled(self):
        source = plistlib.loads((ROOT / "Resources/Info.plist").read_bytes())
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "Info.plist"
            for key, invalid_values in {
                "LSApplicationCategoryType": [None, "public.app-category.utilities"],
                "LSSupportsGameMode": [None, False, "true", 1],
                "GCSupportsGameMode": [None, False, "true", 1],
            }.items():
                for value in invalid_values:
                    with self.subTest(key=key, value=value):
                        info = dict(source)
                        info.pop(key)
                        if value is not None:
                            info[key] = value
                        path.write_bytes(plistlib.dumps(info))
                        with self.assertRaisesRegex(ValueError, key):
                            validate_info_plist(path)

    def test_current_repository_inputs_are_valid(self):
        historical = os.environ.get("HISTORICAL_FULL_UPDATE_ONLY_RECEIPT")
        package = os.environ.get("HISTORICAL_FULL_UPDATE_PACKAGE_RECEIPT")
        # CI keeps the default strict unless an exact historical evidence pair
        # is explicitly provisioned on the test runner outside repository source.
        version, build, items = validate_repository(ROOT, allow_empty=True, allow_stale_release=True,
            verify_published_source=True, historical_receipt=Path(historical) if historical else None,
            historical_package_receipt=Path(package) if package else None)
        info = plistlib.loads((ROOT / "Resources/Info.plist").read_bytes())
        self.assertEqual(version, info["CFBundleShortVersionString"])
        self.assertEqual(build, info["CFBundleVersion"])
        self.assertRegex(version, r"^\d+\.\d+(?:\.\d+)?$")
        self.assertTrue(build.isdigit())
        self.assertGreaterEqual(items, 0)

    def test_a_newer_feed_requires_its_release_commit(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "appcast.xml").write_text(
                '<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">'
                '<channel><item><sparkle:version>109</sparkle:version></item></channel></rss>')
            with self.assertRaisesRegex(ValueError, "published release commit"):
                published_release_for_checkout(root, ("2.4.3", "107"))
            self.assertEqual(published_release_for_checkout(root, ("2.4.3", "109")), ("2.4.3", "109"))

    def test_checkout_resolves_the_plist_from_the_recorded_release(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            subprocess.run(["git", "init", "--quiet", directory], check=True)
            info = root / "Resources/Info.plist"
            info.parent.mkdir()
            info.write_bytes(plistlib.dumps({"CFBundleShortVersionString": "2.4.3", "CFBundleVersion": "109"}))
            subprocess.run(["git", "add", "Resources/Info.plist"], cwd=root, check=True)
            subprocess.run(["git", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
                            "commit", "--quiet", "-m", "Record the shipped plist"], cwd=root, check=True)
            commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=root, text=True).strip()
            (root / "appcast.xml").write_text(
                '<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item>'
                '<sparkle:version>110</sparkle:version><description><![CDATA[<!-- Release commit: '
                + commit + ' -->]]></description></item></channel></rss>')
            self.assertEqual(published_release_for_checkout(root, ("2.4.3", "107")), ("2.4.3", "109"))

    def test_polish_release_versions(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "Info.plist"
            info = plistlib.loads((ROOT / "Resources/Info.plist").read_bytes())
            for version in ("1.7.9", "1.8", "1.8.1", "1.9", "1.9.1", "2.0", "2.0.1", "2.1", "2.1.1", "2.2", "2.2.1", "2.3", "2.4.2", "2.10.1", "3.0", "3.0.1"):
                info["CFBundleShortVersionString"] = version
                path.write_bytes(plistlib.dumps(info))
                self.assertEqual(validate_info_plist(path)[0], version)
            for version in ("1.8-beta", "1.8.1.2", "1.9-beta", "2.0-beta", "2.0.1.2", "2.1-beta", "2.1.1.2", "2.2-beta", "2.2.1.2", "3.0-beta", "3.0.1.2"):
                info["CFBundleShortVersionString"] = version
                path.write_bytes(plistlib.dumps(info))
                with self.assertRaisesRegex(ValueError, "application"):
                    validate_info_plist(path)

    def test_info_plist_rejects_an_invalid_public_key(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "Info.plist"
            info = plistlib.loads((ROOT / "Resources/Info.plist").read_bytes())
            info["SUPublicEDKey"] = base64.b64encode(b"not a key").decode()
            path.write_bytes(plistlib.dumps(info))
            with self.assertRaisesRegex(ValueError, "Ed25519"):
                validate_info_plist(path)

    def test_release_feed_requires_signed_https_enclosures(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "appcast.xml"
            namespace = "http://www.andymatuschak.org/xml-namespaces/sparkle"
            root = ElementTree.Element("rss")
            channel = ElementTree.SubElement(root, "channel")
            item = ElementTree.SubElement(channel, "item")
            ElementTree.SubElement(item, f"{{{namespace}}}version").text = "40"
            ElementTree.SubElement(item, f"{{{namespace}}}shortVersionString").text = "1.5"
            ElementTree.SubElement(item, "enclosure", {
                "url": "http://example.invalid/update.zip",
                f"{{{namespace}}}edSignature": "signed",
            })
            ElementTree.ElementTree(root).write(path, encoding="utf-8", xml_declaration=True)
            with self.assertRaisesRegex(ValueError, "HTTPS"):
                validate_appcast(path)

    def test_signed_https_feed_is_accepted(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "appcast.xml"
            namespace = "http://www.andymatuschak.org/xml-namespaces/sparkle"
            root = ElementTree.Element("rss")
            channel = ElementTree.SubElement(root, "channel")
            item = ElementTree.SubElement(channel, "item")
            ElementTree.SubElement(item, f"{{{namespace}}}version").text = "40"
            ElementTree.SubElement(item, f"{{{namespace}}}shortVersionString").text = "1.5"
            ElementTree.SubElement(item, "enclosure", {
                "url": "https://example.invalid/update.zip",
                f"{{{namespace}}}edSignature": "signed",
            })
            ElementTree.ElementTree(root).write(path, encoding="utf-8", xml_declaration=True)
            self.assertEqual(validate_appcast(path), 1)
            self.assertEqual(validate_appcast(path, expected_release=("1.5", "40")), 1)
            with self.assertRaisesRegex(ValueError, "does not match"):
                validate_appcast(path, expected_release=("1.5", "41"))
            with self.assertRaisesRegex(ValueError, "does not match"):
                validate_appcast(path, expected_release=("1.5.1", "40"))

    def test_empty_feed_is_not_valid_for_a_release(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "appcast.xml"
            root = ElementTree.Element("rss")
            ElementTree.SubElement(root, "channel")
            ElementTree.ElementTree(root).write(path, encoding="utf-8", xml_declaration=True)
            with self.assertRaisesRegex(ValueError, "update item"):
                validate_appcast(path)

    def test_release_match_uses_highest_build_with_enclosure_attributes(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "appcast.xml"
            namespace = "http://www.andymatuschak.org/xml-namespaces/sparkle"
            root = ElementTree.Element("rss")
            channel = ElementTree.SubElement(root, "channel")
            for build in ("38", "40", "39"):
                item = ElementTree.SubElement(channel, "item")
                ElementTree.SubElement(item, "enclosure", {
                    "url": f"https://example.invalid/build{build}.zip",
                    f"{{{namespace}}}edSignature": "signed",
                    f"{{{namespace}}}version": build,
                    f"{{{namespace}}}shortVersionString": "1.5",
                })
            ElementTree.ElementTree(root).write(path)
            self.assertEqual(validate_appcast(path, expected_release=("1.5", "40")), 3)
            with self.assertRaisesRegex(ValueError, "does not match"):
                validate_appcast(path, expected_release=("1.5", "39"))


if __name__ == "__main__":
    unittest.main()
