import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import publication
import release_evidence as evidence


class ReleaseEvidenceTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name) / "source"
        self.root.mkdir()
        self.product = "ultimate-lemmix"
        self.branch = "release/" + self.product
        self.manifest = publication.load_manifest(publication.ROOT)
        self.git("init", "-q", "-b", self.branch)
        self.git("config", "user.email", "test@example.invalid")
        self.git("config", "user.name", "Release test")
        self.git("config", "commit.gpgSign", "false")
        (self.root / "Product.json").write_text(json.dumps({"product": self.product}))
        self.git("add", "Product.json")
        self.git("commit", "-qm", "Fixture")
        self.git("tag", "-a", "candidate", "-m", "Fixture")
        remote = Path(temp.name) / "remote.git"
        self.git("clone", "--bare", "-q", ".", str(remote))
        self.git("remote", "add", "origin", str(remote))

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.root, text=True).strip()

    def source(self):
        return evidence.pushed_source(self.root, self.manifest, self.product, "ios")

    def test_reject_untracked_staged_unpushed_and_wrong_product(self):
        self.assertEqual(self.source()["sourceCommit"], self.git("rev-parse", "HEAD"))
        with self.assertRaises(ValueError):
            evidence.pushed_source(self.root, self.manifest, "ultimate-lemmings", "macos")
        (self.root / "late.swift").write_text("import Foundation")
        with self.assertRaisesRegex(ValueError, "clean"):
            self.source()
        self.git("add", "late.swift")
        with self.assertRaisesRegex(ValueError, "clean"):
            self.source()
        self.git("commit", "-qm", "Local change")
        with self.assertRaisesRegex(ValueError, "origin"):
            self.source()
        self.git("tag", "local")
        self.git("switch", "--detach", "-q", "local")
        with self.assertRaisesRegex(ValueError, "origin"):
            self.source()

    def test_pushed_annotated_tag_and_archive_verification(self):
        self.git("switch", "--detach", "-q", "candidate")
        source = self.source()
        self.assertEqual(source["sourceCommit"], self.git("rev-parse", "candidate^{commit}"))
        archive = self.root.parent / "App.xcarchive"
        archive.mkdir()
        binary = archive / "executable"
        binary.write_bytes(b"original")
        evidence.record(archive, source)
        evidence.verify(archive, source)
        for key in ("sourceCommit", "channel", "platform", "product", "build"):
            with self.assertRaises(ValueError):
                evidence.verify(archive, {**source, key: "different"})
        binary.write_bytes(b"changed")
        with self.assertRaises(ValueError):
            evidence.verify(archive, source)

    def test_preservation_mobile_archives_are_not_sparkle_updates(self):
        product = "ultimate-lemmings"
        branch = self.manifest["editions"][product]["releaseBranch"]
        self.git("switch", "-qc", branch)
        (self.root / "Product.json").write_text(json.dumps({"product": product}))
        self.git("commit", "-qam", "Select the preservation product")
        self.git("push", "-q", "origin", branch)
        for platform, channel in [("macos", "sparkle"), ("ios", "sideload"), ("tvos", "sideload")]:
            source = evidence.pushed_source(self.root, self.manifest, product, platform)
            self.assertEqual(source["channel"], channel)

    def test_preflight_before_compiler_and_forward_verified_path(self):
        path = self.root.parent / "FanRuntime.zip"
        with patch.dict(os.environ, ULTIMATE_LEMMIX_FAN_RUNTIME=str(path)):
            for platform in ["ios", "tvos"]:
                if path.exists():
                    path.unlink()
                def build():
                    publication.run_build(self.root, self.manifest, self.product, platform, ["build"],
                                          runner=lambda *a, **k: self.fail("Compiler ran before the digest check"))
                with self.assertRaisesRegex(ValueError, "ULTIMATE_LEMMIX_FAN_RUNTIME"):
                    build()
                path.write_bytes(b"wrong")
                with self.assertRaisesRegex(ValueError, "ULTIMATE_LEMMIX_FAN_RUNTIME"):
                    build()
                with patch.object(publication, "FAN_RUNTIME_SHA256", hashlib.sha256(b"wrong").hexdigest()):
                    command = []
                    self.assertEqual(publication.preflight_runtime(self.root, command), path)
                    self.assertIn("ULTIMATE_LEMMIX_FAN_RUNTIME=" + str(path), command)
