#!/usr/bin/env python3
"""Record and compare every source, fixture and packaged input used by the audit."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys

project, resources, fixtures, output = map(Path, sys.argv[1:5])
roots = [project / "Sources/NxlvKit", project / "Tools/ClassicValidation",
         project / "Tools/ClassicSolver/StandaloneProgressSupport.swift",
         project / "Sources/LemmingsLocal/GameAssetCache.swift",
         project / "Sources/LemmingsLocal/FanLevelLibrary.swift",
         project / "Sources/LemmingsAppCore/Collections/ClassicSourceRevision.swift",
         project / "Resources/Progression/bundled-playable-exclusions.json",
         project / "Scripts/run-classic-validation.sh", resources / "Ports",
         resources / "LevelPacks", fixtures / "Tests/ClassicDOSCompletionTests/Fixtures",
         fixtures / "Tests/ClassicFamilyCompletionTests/Fixtures"]
# Keep the repository evidence mandatory. A separate fixture root can supply other recordings.
recordings = ["Artifacts/LearningJourney/candidate-solutions.json",
              "Artifacts/ClassicProgression/verified-fan-replays.json",
              "Artifacts/ClassicProgression/verified-fan-replays",
              "Artifacts/DifficultyEvaluation/golems-phase-shift-replays",
              "Artifacts/DifficultyEvaluation/golems-retimed-replays"]
roots.extend(project / path for path in recordings)
optional = [fixtures / "Documentation/ReleaseReadiness/2.0-build83"
            / "classic-fan-fingerprinted-audit-2026-10-16/fingerprinted-winning-replays.jsonl",
            resources / "Progression/bundled-playable-exclusions.json"]
if fixtures != project:
    optional.extend(fixtures / path for path in recordings)
roots.extend(path for path in optional if path.exists())
paths = set()
for root in roots:
    if not root.exists():
        sys.exit("Missing input: " + str(root))
    paths.update([root] if root.is_file() else (p for p in root.rglob("*") if p.is_file() and "__pycache__" not in p.parts))
hashes = {}
for path in sorted(paths):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    hashes[str(path)] = digest.hexdigest()
manifest = {"source": subprocess.check_output(["git", "-C", str(project), "rev-parse", "HEAD"], text=True).strip(),
            "files": hashes}
output.mkdir(parents=True, exist_ok=True)
if len(sys.argv) > 5 and sys.argv[5] == "--check":
    original = json.loads((output / "inputs.json").read_text())
    changed = sorted(key for key in set(original["files"]) | set(hashes) if original["files"].get(key) != hashes.get(key))
    (output / "input-drift.json").write_text(json.dumps({"changed": changed}, indent=2) + "\n")
    sys.exit(1 if changed else 0)
(output / "inputs.json").write_text(json.dumps(manifest, indent=2) + "\n")
