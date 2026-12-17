import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from xml.etree import ElementTree


ROOT = Path(__file__).resolve().parents[2]
SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"


class ReleasePublicationTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        root = Path(self.directory.name)
        self.repository = root / "repository"
        for relative in ["Scripts", "Tools/Publication", "Tools/ReleaseReadiness", "Resources/Publishing"]:
            shutil.copytree(ROOT / relative, self.repository / relative,
                            ignore=shutil.ignore_patterns("__pycache__"))
        # The release command also invokes the localisation gate. Test the invocation
        # here without copying the production application and its translation catalogue.
        localisation = self.repository / "Tools/Localisation/catalogue.py"
        localisation.parent.mkdir()
        localisation.write_text("import sys\nassert sys.argv[1:] == ['--release']\n"
                                "print('Fixture localisation gate ran')\n")
        (self.repository / "Product.json").write_text('{"product":"ultimate-lemmings"}')
        (self.repository / "appcast.xml").write_text("<rss><channel/></rss>")
        metadata = self.repository / "Resources/Publishing/ultimate-lemmings.json"
        manifest = json.loads(metadata.read_text())
        manifest["version"] = "1.5"
        manifest["platforms"]["macos"]["build"] = 45
        metadata.write_text(json.dumps(manifest))
        subprocess.run(["git", "init", "-q", "-b", "release/ultimate-lemmings"], cwd=self.repository, check=True)
        # Prevent detached maintenance from writing during fixture cleanup.
        subprocess.run(["git", "config", "maintenance.auto", "false"], cwd=self.repository, check=True)
        subprocess.run(["git", "add", "."], cwd=self.repository, check=True)
        subprocess.run(["git", "-c", "user.name=Release test", "-c", "user.email=test@example.invalid",
                        "commit", "-qm", "Create isolated publication fixture"], cwd=self.repository, check=True)
        self.commit = subprocess.check_output(
            ["git", "rev-parse", "HEAD"], cwd=self.repository, text=True
        ).strip()
        self.archive = root / "UltimateLemmings-1.5-build45.zip"
        self.archive.write_bytes(b"test update archive")
        self.slim = root / "UltimateLemmings-1.5-build45-slim.zip"
        self.slim.write_bytes(b"slim download")
        self.notes = root / "ReleaseNotes.md"
        self.notes.write_text(f"Build: 45\nRelease commit: {self.commit}\n")
        self.appcast = root / "appcast.xml"
        self.write_appcast()

    def write_appcast(self, *, length=None, commit=None):
        root = ElementTree.Element("rss")
        channel = ElementTree.SubElement(root, "channel")
        item = ElementTree.SubElement(channel, "item")
        ElementTree.SubElement(item, f"{{{SPARKLE}}}version").text = "45"
        ElementTree.SubElement(item, f"{{{SPARKLE}}}shortVersionString").text = "1.5"
        ElementTree.SubElement(item, "description").text = (
            f"Release commit: {commit or self.commit}"
        )
        ElementTree.SubElement(item, "enclosure", {
            "url": f"https://example.invalid/{self.archive.name}",
            "length": str(length if length is not None else self.archive.stat().st_size),
            f"{{{SPARKLE}}}edSignature": "signed",
        })
        ElementTree.ElementTree(root).write(self.appcast, encoding="utf-8")

    def run_publication(self, *options, **extra):
        env = dict(os.environ, RELEASE_TAG="v1.5.0", RELEASE_VERSION="1.5",
                   RELEASE_COMMIT=self.commit, RELEASE_NOTES_PATH=str(self.notes),
                   APPCAST_PATH=str(self.appcast), DOWNLOAD_ZIP=str(self.slim),
                   RELEASE_APPROVED="0", GITHUB_REPOSITORY="ErikVeland/Lemmings",
                   GIT_ALLOW_PROTOCOL="file", PYTHONDONTWRITEBYTECODE="1")
        env.update(extra)
        return subprocess.run(
            ["zsh", "Scripts/publish-github-release.sh", *options, str(self.archive)],
            cwd=self.repository, env=env, capture_output=True, text=True, check=False
        )

    def test_check_accepts_matching_inputs_without_publication(self):
        result = self.run_publication("--check")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS publication inputs", result.stdout)

    def test_check_rejects_wrong_archive_length(self):
        self.write_appcast(length=1)
        result = self.run_publication("--check")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("archive length", result.stderr)

    def test_check_requires_a_slim_download(self):
        result = self.run_publication("--check", DOWNLOAD_ZIP="")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("required slim fresh-install archive", result.stderr)

    def test_check_rejects_a_missing_slim_download(self):
        self.slim.unlink()
        result = self.run_publication("--check")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("download archive does not exist", result.stderr)

    def test_check_rejects_wrong_feed_commit(self):
        self.write_appcast(commit="0" * 40)
        result = self.run_publication("--check")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("frozen commit", result.stderr)

    def test_check_accepts_a_matching_slim_download(self):
        slim = self.archive.with_name("UltimateLemmings-1.5-build45-slim.zip")
        slim.write_bytes(b"slim download")
        result = self.run_publication("--check", DOWNLOAD_ZIP=str(slim))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_check_allows_notes_that_name_the_slim_download(self):
        slim = self.archive.with_name("UltimateLemmings-1.5-build45-slim.zip")
        slim.write_bytes(b"slim download")
        text = self.appcast.read_text().replace("Release commit:", f"New players: {slim.name}. Release commit:")
        self.appcast.write_text(text)
        result = self.run_publication("--check", DOWNLOAD_ZIP=str(slim))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_check_rejects_an_appcast_that_offers_the_slim_download(self):
        slim = self.archive.with_name("UltimateLemmings-1.5-build45-slim.zip")
        slim.write_bytes(b"slim download")
        self.appcast.write_text(self.appcast.read_text().replace(
            "</channel>", f'<item><enclosure url="https://example.invalid/{slim.name}" /></item></channel>'))
        result = self.run_publication("--check", DOWNLOAD_ZIP=str(slim))
        self.assertNotEqual(result.returncode, 0)

    def test_check_rejects_a_misnamed_slim_download(self):
        slim = self.archive.with_name("UltimateLemmings-1.5-build44-slim.zip")
        slim.write_bytes(b"slim download")
        result = self.run_publication("--check", DOWNLOAD_ZIP=str(slim))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("download archive name", result.stderr)

    def test_publication_requires_approval(self):
        result = self.run_publication()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("RELEASE_APPROVED=1", result.stderr)

    def test_publication_rejects_the_other_product_branch_before_upload(self):
        subprocess.run(["git", "switch", "-qc", "release/ultimate-lemmix"], cwd=self.repository, check=True)
        result = self.run_publication(RELEASE_APPROVED="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Publish from release/ultimate-lemmings", result.stderr)

    def prepare_publication(self):
        root = self.archive.parent
        remote = root / "origin.git"
        subprocess.run(["git", "clone", "-q", "--bare", ".", str(remote)], cwd=self.repository, check=True)
        subprocess.run(["git", "remote", "add", "origin", str(remote)], cwd=self.repository, check=True)
        self.base = subprocess.check_output(["git", "rev-parse", "HEAD:appcast.xml"],
                                            cwd=self.repository, text=True).strip()
        self.appcast.write_text(self.appcast.read_text().replace(
            "https://example.invalid/", "https://github.com/ErikVeland/Lemmings/releases/download/v1.5/"))
        subprocess.run([sys.executable, "-B", "Tools/Publication/release_evidence.py", "record", self.commit,
                        str(self.archive), str(self.slim), "--feed", str(self.appcast)],
                       env=dict(os.environ, GIT_ALLOW_PROTOCOL="file"), cwd=self.repository, check=True)
        binary = root / "bin"
        binary.mkdir()
        self.log = root / "gh.log"
        gh = binary / "gh"
        gh.write_text("""#!/bin/zsh
set -eu
print -rl -- "$@" >> "$GH_TEST_LOG"
case "$1 $2" in
  'auth status') ;;
  'release view') [[ "$GH_TEST_RELEASE" == existing ]] ;;
  'release create'|'release upload') touch "$GH_TEST_LOG.upload" ;;
  'api repos/ErikVeland/Lemmings/git/matching-refs/tags/v1.5')
    if [[ "$GH_TEST_RELEASE" == existing || -f "$GH_TEST_LOG.upload" ]]; then
      print -r -- "$GH_TEST_TAG"
    fi ;;
  'api repos/ErikVeland/Lemmings/contents/appcast.xml?ref=main')
    if [[ -f "$GH_TEST_LOG.upload" ]]; then
      print -r -- "$GH_TEST_AFTER"
    else
      print -r -- "$GH_TEST_BASE"
    fi ;;
  'api --method') [[ "$3" == PUT && "${@[-1]}" == "sha=${GH_TEST_CURRENT:-$GH_TEST_BASE}" ]] ;;
  *) exit 9 ;;
esac
""")
        gh.chmod(0o755)
        return dict(RELEASE_APPROVED="1", RELEASE_TAG="v1.5", GH_TEST_LOG=str(self.log),
                    GH_TEST_BASE=self.base, GH_TEST_AFTER=self.base, GH_TEST_RELEASE="existing",
                    GH_TEST_TAG=json.dumps({"type": "commit", "sha": self.commit}),
                    PATH=f"{binary}:{os.environ['PATH']}")

    def test_publication_uploads_delta_with_spaces_in_name(self):
        patch = self.archive.with_name("Ultimate Lemmings45-44.delta")
        patch.write_bytes(b"patch")
        tree = ElementTree.parse(self.appcast)
        channel = tree.find("channel")
        item = channel.find("item")
        deltas = ElementTree.SubElement(item, f"{{{SPARKLE}}}deltas")
        ElementTree.SubElement(deltas, "enclosure", {
            "url": "https://example.invalid/Ultimate%20Lemmings45-44.delta",
            "length": "5", f"{{{SPARKLE}}}deltaFrom": "44",
            f"{{{SPARKLE}}}edSignature": "signed"})
        tree.write(self.appcast)
        result = self.run_publication(**self.prepare_publication())
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Fixture localisation gate ran", result.stdout)
        self.assertIn(str(patch.resolve()), self.log.read_text().splitlines())
        self.assertIn("sha=" + self.base, self.log.read_text().splitlines())

    def test_new_release_checks_tag_after_creation(self):
        env = self.prepare_publication()
        result = self.run_publication(**dict(env, GH_TEST_RELEASE="new"))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("create", self.log.read_text().splitlines())
        self.assertIn("PUT", self.log.read_text().splitlines())

    def test_mismatched_destination_blocks_upload(self):
        env = self.prepare_publication()
        for change, message in [
            (dict(RELEASE_TAG="v1.4"), "Publish v1.5"),
            (dict(GITHUB_REPOSITORY="example/fork"), "Publish v1.5"),
            (dict(GH_TEST_TAG=json.dumps({"type": "commit", "sha": "a" * 40})), "different release commit"),
            (dict(GH_TEST_TAG=""), "no matching tag"),
            (dict(GH_TEST_BASE="b" * 40), "published appcast changed"),
        ]:
            with self.subTest(change=change):
                result = self.run_publication(**dict(env, **change))
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(message, result.stderr)
                self.assertFalse({"upload", "create", "PUT"}.intersection(self.log.read_text().splitlines()))

    def test_feed_change_during_upload_prevents_write(self):
        env = self.prepare_publication()
        result = self.run_publication(**dict(env, GH_TEST_AFTER="c" * 40))
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("published appcast changed", result.stderr)
        self.assertIn("upload", self.log.read_text().splitlines())
        self.assertNotIn("PUT", self.log.read_text().splitlines())

    def test_feed_change_at_write_fails_without_retry(self):
        env = self.prepare_publication()
        result = self.run_publication(**dict(env, GH_TEST_CURRENT="d" * 40))
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.log.read_text().splitlines().count("PUT"), 1)
        self.assertIn("sha=" + self.base, self.log.read_text().splitlines())
        self.assertNotIn("Published v1.5", result.stdout)


if __name__ == "__main__":
    unittest.main()
