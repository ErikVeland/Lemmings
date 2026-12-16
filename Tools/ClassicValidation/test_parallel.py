import json
from pathlib import Path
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
            with self.assertRaises(ValueError):
                merge([parts[0], parts[0]], root)
            for body in ['{"source":"pack1/1"}', '{"source":"pack1/1"}\n{"source":"different"}',
                         '{"source":"pack1/1"}\n{"source":"original/0"}\n{}']:
                with self.subTest(body=body), self.assertRaises(ValueError):
                    (parts[1] / filename).write_text(body)
                    merge(parts, root)


if __name__ == "__main__":
    unittest.main()
