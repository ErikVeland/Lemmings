import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import release_destination as destination
from release_evidence import digest, record


class ReleaseDestinationTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        root = Path(folder.name)
        self.update = root / "UltimateLemmings-3.3-build127.zip"
        self.update.write_bytes(b"sample")
        self.delta = root / "Old Name.delta"
        self.feed = root / "appcast.xml"
        self.prefix = "https://github.com/ErikVeland/Lemmings/releases/download/v3.3/"

    def write_feed(self, *, full=None, delta=None):
        self.feed.write_text(f"""<rss xmlns:sparkle="{destination.SPARKLE_NAMESPACE}"><channel>
        <item><sparkle:version>127</sparkle:version>
          <enclosure url="{full or self.prefix + self.update.name}"/>
          <sparkle:deltas><enclosure url="{delta or self.prefix + 'Old%20Name.delta'}"/></sparkle:deltas>
        </item>
        <item><enclosure sparkle:version="31" url="https://old.example.invalid/v1.1/archive.zip"/></item>
        </channel></rss>""")
        record(self.update, {"version": "3.3", "build": 127, "appcastSHA256": digest(self.feed)})

    def check_feed(self, version="3.3", build=127):
        destination.verify_destination("ErikVeland/Lemmings", "v" + version, version, build,
                                       self.feed, self.update, [self.delta])

    def test_historical_urls_do_not_change(self):
        self.write_feed()
        original = self.feed.read_bytes()
        self.check_feed()
        self.assertEqual(self.feed.read_bytes(), original)

    def test_full_and_delta_urls_must_match_the_published_assets(self):
        for replacement in [
            dict(full=self.prefix.replace("/v3.3/", "/v3.2/") + self.update.name),
            dict(full=self.prefix.replace("github.com", "example.invalid") + self.update.name),
            dict(delta=self.prefix.replace("ErikVeland", "other") + "Old%20Name.delta"),
            dict(delta=self.prefix + "Old%20Name.delta?token=1"),
            dict(delta=self.prefix + "dir%2FOld%20Name.delta"),
        ]:
            with self.subTest(replacement=replacement), self.assertRaisesRegex(ValueError, "destination"):
                self.write_feed(**replacement)
                self.check_feed()

    def test_bind_release_inputs_to_receipt(self):
        self.write_feed()
        for override in [dict(version="3.4"), dict(build=128)]:
            with self.subTest(override=override), self.assertRaisesRegex(ValueError, "receipt"):
                self.check_feed(**override)
        self.feed.write_text(self.feed.read_text() + "\n")
        with self.assertRaisesRegex(ValueError, "receipt"):
            self.check_feed()

    def test_annotated_tag_must_resolve_to_the_frozen_commit(self):
        tag = json.dumps({"type": "tag", "sha": "b" * 40})
        target = json.dumps({"object": {"type": "commit", "sha": "a" * 40}})
        with patch.object(destination, "github", side_effect=[tag, target]) as api:
            destination.verify_tag("v3.3", "a" * 40, required=True)
            api.assert_called_with("git/tags/" + "b" * 40)
        with patch.object(destination, "github", side_effect=[tag, target]):
            with self.assertRaisesRegex(ValueError, "different release commit"):
                destination.verify_tag("v3.3", "c" * 40, required=True)

    def test_failed_tag_query_does_not_imply_a_new_tag(self):
        with patch.object(destination, "github", side_effect=subprocess.CalledProcessError(1, "gh")):
            with self.assertRaises(subprocess.CalledProcessError):
                destination.verify_tag("v3.3", "a" * 40, required=False)
