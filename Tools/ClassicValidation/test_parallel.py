import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from parallel import merge


class MergeTests(unittest.TestCase):
    def test_merge_preserves_disjoint_fan_levels_and_shared_official_evidence(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            filename = "fingerprinted-winning-replays.jsonl"
            official = {"collection": "lemmings", "source": "original/0", "status": "winning-replay",
                        "sourceWitness": "route"}
            parts = []
            for i in range(2):
                part = root / str(i)
                part.mkdir()
                won = dict(official, collection="fan", source=f"pack{i}/1", sourceWitness=f"route{i}")
                rows = [official.copy(), won] if i == 0 else [won, official.copy()]
                replays = []
                for index, row in enumerate(rows, 1):
                    row["witness"] = f"{filename}#{index}"
                    replays.append(json.dumps({"source": row["source"]}))
                (part / filename).write_text("\n".join(replays))
                rows.append({"collection": "fan", "source": f"pack{i}/0", "status": "unverified"})
                (part / "levels.jsonl").write_text("\n".join(map(json.dumps, rows)))
                (part / "packs.json").write_text(json.dumps([{"pack": f"pack{i}"}]))
                parts.append(part)
            merge(parts, root)
            levels = [json.loads(line) for line in (root / "levels.jsonl").read_text().splitlines()]
            self.assertEqual(len(levels), 5)
            replays = [json.loads(line) for line in (root / filename).read_text().splitlines()]
            self.assertEqual(len(replays), 3)
            for row in levels:
                if row["status"] == "winning-replay":
                    index = int(row["witness"].split("#")[1])
                    self.assertEqual(replays[index - 1]["source"], row["source"])
            self.assertEqual(len(json.loads((root / "packs.json").read_text())), 2)
            self.assertEqual(json.loads((root / "summary.json").read_text())["fan"]["unverified"], 2)
            outputs = [root / f for f in (filename, "levels.jsonl", "packs.json", "summary.json")]
            first = [p.read_bytes() for p in outputs]
            merge(list(reversed(parts)), root)
            self.assertEqual([p.read_bytes() for p in outputs], first)
            with self.assertRaises(ValueError):
                merge([parts[0], parts[0]], root)
            for body in ['{"source":"pack1/1"}', '{"source":"pack1/1"}\n{"source":"different"}',
                         '{"source":"pack1/1"}\n{"source":"original/0"}\n{}']:
                with self.subTest(body=body), self.assertRaises(ValueError):
                    (parts[1] / filename).write_text(body)
                    merge(parts, root)


@unittest.skipUnless(os.environ.get("CLASSIC_AUDIT_BINARY") and os.environ.get("CLASSIC_AUDIT_RESOURCES"),
                     "Set CLASSIC_AUDIT_BINARY and CLASSIC_AUDIT_RESOURCES to run the native verifier.")
class CandidateTests(unittest.TestCase):
    def test_selects_first_valid_key_for_duplicate_solutions(self):
        fixture = Path("Tests/ClassicDOSCompletionTests/Fixtures")
        replay = json.loads((Path(__file__).resolve().parents[2] / fixture / "fun-01.json").read_text())
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / fixture).mkdir(parents=True)
            (root / "Tests/ClassicFamilyCompletionTests/Fixtures").mkdir(parents=True)
            (root / "LevelPacks").mkdir()
            (root / "Ports").symlink_to(Path(os.environ["CLASSIC_AUDIT_RESOURCES"]).resolve() / "Ports")
            candidates = root / "Artifacts/LearningJourney/candidate-solutions.json"
            candidates.parent.mkdir(parents=True)
            choices = {f"valid-{i:02d}": replay for i in reversed(range(16))}
            choices["invalid"] = dict(replay, expected=dict(replay["expected"], saved=0))
            candidates.write_text(json.dumps(choices))
            output = root / "audit"
            # The isolated catalogue has a solution for the first level only.
            result = subprocess.run([os.environ["CLASSIC_AUDIT_BINARY"], root, output, root],
                                    capture_output=True, text=True, timeout=120)
            self.assertEqual(result.returncode, 1, result.stderr)
            rows = [json.loads(line) for line in (output / "levels.jsonl").read_text().splitlines()]
            row = next(r for r in rows if r["source"] == "lemmings_dos_1991-07-30/0")
            self.assertEqual(row["status"], "winning-replay")
            self.assertEqual(row["sourceWitness"], str(candidates.relative_to(root)) + "#valid-00")


if __name__ == "__main__":
    unittest.main()
