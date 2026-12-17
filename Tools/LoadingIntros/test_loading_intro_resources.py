import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

import loading_intro_resources as collection
sys.path.insert(0, str(collection.ROOT / "Tools/AlternativeAssets"))
import sequel_packs


class LoadingIntroResourceTests(unittest.TestCase):
    def test_original_release_music_and_credits_are_preserved(self):
        files = collection.resources()
        manifest = json.loads(files["LoadingIntros/manifest.json"])
        historical = json.loads((collection.ROOT /
            "Documentation/ReleaseReadiness/2.7.1-build113/LoadingIntroModules.json").read_bytes())
        originals = [{"name": row["name"], "bytes": row["bytes"], "sha256": row["originalSHA256"],
                      "credit": row["credit"]} for row in manifest["files"]]
        self.assertEqual(originals, historical["files"])
        self.assertFalse(manifest["source"]["restoredBytesUnchanged"])
        self.assertTrue(manifest["source"]["musicalDataUnchanged"])
        self.assertEqual(manifest["credits"]["sha256"],
                         "079df4feee13da8e226c5e52ee649db989e03a4af3850703dba1469d7ee5abd4")
        for row in manifest["files"]:
            if "sanitisedMetadata" in row:
                self.assertNotEqual(row["sha256"], row["originalSHA256"])
            else:
                self.assertEqual(row["sha256"], row["originalSHA256"])
        self.assertEqual(sum(row["bytes"] for row in manifest["files"]), 224498)
        self.assertEqual(len(files), 13)
        self.assertIn("LoadingIntros/" + manifest["credits"]["name"], files)

    def test_sanitised_modules_keep_original_musical_data_and_safe_attribution(self):
        expected = {
            "4-Mat - Starworx.mod": ("Starworx", "4-Mat",
                "a6329ccc2fe46aad718db912f1228ec124073209ae52c6fd93d0855769632859"),
            "Mel O'Dee - Scales of Joy.mod": ("Scales of Joy", "Mel O'Dee",
                "36f2914bdc52144b8aa5e6ba006fe29f4c841db1aa240a837fdf735e5672393b"),
            "Monty - Track He Hit.mod": ("Track He Hit", "Monty",
                "5b601fd826811ddd02b0c8fae1c04957cdad943e974210e27761dc4a569ff0fd"),
        }
        files = collection.resources()
        manifest = json.loads(files["LoadingIntros/manifest.json"])
        sanitised = {row["name"]: row for row in manifest["files"] if "sanitisedMetadata" in row}
        self.assertEqual(set(sanitised), set(expected))
        records = manifest["metadataSanitisation"]["files"]
        self.assertEqual({row["name"] for row in records}, set(expected))
        self.assertTrue(all(row["nonMetadataBytesChanged"] == 0 for row in records))
        for name, (title, composer, musical_hash) in expected.items():
            with self.subTest(name=name):
                data = files["LoadingIntros/" + name]
                self.assertEqual(sanitised[name]["musicalDataSHA256"], musical_hash)
                self.assertEqual(hashlib.sha256(collection.musical_data(data)).hexdigest(), musical_hash)
                self.assertEqual(data[0:20], title.encode("ascii").ljust(20, b"\0"))
                self.assertEqual(data[20:42], composer.encode("ascii").ljust(22, b"\0"))
                for index in range(1, 31):
                    offset = 20 + index * 30
                    self.assertEqual(data[offset:offset + 22], bytes(22))

    def test_sanitisation_changes_only_song_title_and_sample_names(self):
        original = bytes(index % 256 for index in range(4096))
        sanitised = collection.sanitise_metadata(original, "Safe track", "Composer")
        allowed = set(range(20))
        for index in range(31):
            allowed.update(range(20 + index * 30, 42 + index * 30))
        self.assertEqual(len(sanitised), len(original))
        self.assertTrue(any(before != after for before, after in zip(original, sanitised)))
        self.assertTrue(all(before == after for index, (before, after) in enumerate(zip(original, sanitised))
                            if index not in allowed))
        self.assertEqual(collection.musical_data(original), collection.musical_data(sanitised))
        self.assertEqual(sanitised[950:], original[950:])

    def test_musical_changes_fail_even_if_the_whole_file_hash_is_updated(self):
        with tempfile.TemporaryDirectory() as temporary:
            source = Path(temporary) / "collection"
            shutil.copytree(collection.SOURCE, source)
            manifest_path = source / "manifest.json"
            manifest = json.loads(manifest_path.read_bytes())
            row = next(row for row in manifest["files"] if "sanitisedMetadata" in row)
            module = source / row["name"]
            changed = bytearray(module.read_bytes())
            changed[1084] ^= 1
            module.write_bytes(changed)
            row["sha256"] = hashlib.sha256(changed).hexdigest()
            manifest_path.write_text(json.dumps(manifest))
            with self.assertRaisesRegex(ValueError, "changed musical data outside its text metadata"):
                collection.resources(source)

    def test_copy_retains_all_reviewed_bytes_and_original_credits(self):
        with tempfile.TemporaryDirectory() as temporary:
            destination = Path(temporary) / "Resources"
            files = collection.copy_into(destination)
            for name, data in files.items():
                self.assertEqual((destination / name).read_bytes(), data)
            self.assertEqual(collection.copy_into(destination), files)

    def test_missing_changed_and_extra_modules_cannot_pass_packaging(self):
        files = collection.resources()
        name = next(name for name in files if name.endswith(".mod"))
        for candidate in ({key: data for key, data in files.items() if key != name},
                          {**files, name: files[name][:-1]},
                          {**files, "LoadingIntros/unreviewed.mod": files[name]}):
            with self.subTest(paths=sorted(candidate)), self.assertRaises(ValueError):
                collection.verify_packaged(candidate)

    def test_source_links_and_modified_bytes_are_rejected(self):
        with tempfile.TemporaryDirectory() as temporary:
            source = Path(temporary) / "collection"
            shutil.copytree(collection.SOURCE, source)
            module = next(source.glob("*.mod"))
            original = module.read_bytes()
            module.write_bytes(original[:-1])
            with self.assertRaises(ValueError):
                collection.resources(source)
            module.unlink()
            module.symlink_to(collection.SOURCE / module.name)
            with self.assertRaises(ValueError):
                collection.resources(source)

    def test_both_mobile_products_receive_modules_and_widgets_exclude_them(self):
        files = collection.resources()
        files.update(sequel_packs.files())
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source = root / "prepared"
            collection.copy_into(source)
            sequel_packs.stage(source)
            rows = [{"path": name, "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()}
                    for name, data in sorted(files.items())]
            (source / "ultimate-lemmix-mobile-resources.json").write_text(json.dumps({
                "schemaVersion": 1, "kind": "ultimate-lemmix-full-game-mobile-resources", "files": rows}))
            for bundle, scope in (("UltimateLemmixIOS.app", "app"), ("UltimateLemmixTVOS.app", "app"),
                                  ("DeskClockWidget.appex", "widget")):
                with self.subTest(bundle=bundle):
                    destination = root / bundle
                    result = subprocess.run([sys.executable,
                        str(collection.ROOT / "Apps/UltimateLemmixSupport/copy_resources.py"),
                        "--source", str(source), "--destination", str(destination), "--scope", scope],
                        capture_output=True, text=True,
                        env={**os.environ, "ULTIMATE_LEMMIX_RELEASE_CHECKS": "0"})
                    self.assertEqual(result.returncode, 0, result.stderr)
                    receipt = json.loads((destination / "ultimate-lemmix-resource-receipt.json").read_bytes())
                    if scope == "app":
                        self.assertEqual(receipt["files"], rows)
                        collection.verify_packaged({name: (destination / name).read_bytes() for name in files})
                        sequel_packs.verify_packaged({name: (destination / name).read_bytes() for name in files})
                    else:
                        self.assertEqual(receipt["files"], [])
                        self.assertFalse((destination / "LoadingIntros").exists())

    def test_mobile_build_rejects_old_prepared_profile_without_modules(self):
        with tempfile.TemporaryDirectory() as temporary:
            source = Path(temporary) / "prepared"
            source.mkdir()
            (source / "ultimate-lemmix-mobile-resources.json").write_text(json.dumps({
                "schemaVersion": 1, "kind": "ultimate-lemmix-full-game-mobile-resources", "files": []}))
            result = subprocess.run([sys.executable,
                str(collection.ROOT / "Apps/UltimateLemmixSupport/copy_resources.py"),
                "--source", str(source), "--destination", str(Path(temporary) / "UltimateLemmixTVOS.app"),
                "--scope", "app"], capture_output=True, text=True,
                env={**os.environ, "ULTIMATE_LEMMIX_RELEASE_CHECKS": "0"})
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("all 11 reviewed loading-intro MODs", result.stderr)


if __name__ == "__main__":
    unittest.main()
