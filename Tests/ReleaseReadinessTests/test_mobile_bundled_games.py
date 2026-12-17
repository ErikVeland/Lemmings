import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest
import zipfile
from unittest.mock import patch

TOOLS = Path(__file__).resolve().parents[2] / "Tools/IOSBeta"
sys.path.insert(0, str(TOOLS))
import games
sys.path.insert(0, str(TOOLS.parent / "AlternativeAssets"))
import neo_community
import neo_starter


class MobileBundledGamesTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.app = self.root / "Mobile.app"
        self.app.mkdir()
        self.ports = self.root / "Ports"
        self.neo = self.root / "NeoLemmix"
        self.addCleanup(patch.stopall)
        patch.object(games, "PORTS", self.ports).start()
        patch.object(games, "NEOLEMMIX", self.neo).start()
        for name, required in games.REQUIRED.items():
            for relative in required:
                path = self.ports / name / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                if relative in ("STYLES", "GRAPHICS"):
                    path.mkdir()
                else:
                    path.write_bytes(relative.encode())
            (self.ports / name / "GAME.EXE").write_bytes(b"code")
            (self.ports / name / "SAVE.SAV").write_bytes(b"save")
        self.sounds = ["chain.wav", *(f"sound-{i}.wav" for i in range(8))]
        self.archive = self.root / "game.zip"
        patch.object(neo_community, "game_archive", return_value=self.archive).start()
        self.write_archive()
        # Pin the synthetic tree. Production checks still verify the complete inventory.
        files = neo_community.community_files()
        rows = sorted((path.removeprefix("NeoLemmix/"), hashlib.sha256(data).hexdigest())
                      for path, data in files.items())
        pin = hashlib.sha256(json.dumps(rows, separators=(",", ":")).encode()).hexdigest()
        patch.object(neo_starter, "RELEASE", pin).start()

    def write_archive(self, *, damaged=False):
        prefix = neo_community.V2_ROOT + "NeoLemmix/"
        manifest = {"soundSHA256": {name: hashlib.sha256(name.encode()).hexdigest() for name in self.sounds}}
        with zipfile.ZipFile(self.archive, "w") as archive:
            for pack, count in neo_community.PACKS.items():
                if pack != "Fiat Lem!":
                    for index in range(count):
                        archive.writestr(f"{prefix}levels/{pack}/{index}.nxlv", b"level")
            for index in range(70):
                archive.writestr(f"{prefix}styles/{index}/theme.nxtm", b"style")
            for name in self.sounds:
                data = b"changed" if damaged and name == "chain.wav" else name.encode()
                archive.writestr(prefix + "sound/" + name, data)
            archive.writestr(prefix + "manifest.json", json.dumps(manifest))

    def test_bundles_sequels_and_all_neo_assets_and_extracts_native_l2_art(self):
        with patch.object(games.subprocess, "run") as extract:
            games.copy_into_app(self.app)
        self.assertEqual(extract.call_count, 1)
        for name in games.REQUIRED:
            self.assertFalse((self.app / "Ports" / name / "GAME.EXE").exists())
            self.assertFalse((self.app / "Ports" / name / "SAVE.SAV").exists())
            self.assertTrue((self.app / "Ports" / name / games.REQUIRED[name][0]).is_file())
        levels = self.app / "NeoLemmix/levels"
        self.assertEqual(len(list(levels.rglob("*.nxlv"))), 874)
        self.assertEqual((levels / "NeoLemmix_Introduction_Pack/0.nxlv").read_bytes(), b"level")
        for name in self.sounds:
            self.assertEqual((self.app / "NeoLemmix/sound" / name).read_bytes(), name.encode())

    def test_missing_game_fails_normal_build(self):
        (self.ports / "Lemm2/LEVELS/LEVEL000.DAT").unlink()
        with self.assertRaisesRegex(ValueError, "Missing Lemm2"):
            games.copy_into_app(self.app)

    def test_source_gate_cleans_stale_data_and_can_build_without_corpus(self):
        with patch.object(games.subprocess, "run"):
            games.copy_into_app(self.app)
        with patch.object(games, "PORTS", self.root / "missing"), patch.object(games, "NEOLEMMIX", self.root / "missing"):
            games.copy_into_app(self.app, source_gate=True)
        self.assertFalse((self.app / "Ports/Lemm2").exists())
        self.assertFalse((self.app / "Ports/LEM3CD").exists())
        self.assertFalse((self.app / "NeoLemmix").exists())

    def test_tampered_neo_sound_fails_build(self):
        self.write_archive(damaged=True)
        with patch.object(games.subprocess, "run"), self.assertRaisesRegex(ValueError, "NeoLemmix sound"):
            games.copy_into_app(self.app)
