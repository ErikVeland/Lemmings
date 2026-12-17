"""Bundle the same sequel and NeoLemmix data used by the Mac app."""
import os
from pathlib import Path
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
PORTS = ROOT / "Sources/Ports"
NEOLEMMIX = ROOT / "Content/NeoLemmix"
# Match Scripts/bundle-game-data.sh. Native interpreters do not use DOS code or saves.
EXCLUDED = {".exe", ".com", ".bat", ".rko", ".rkb", ".ini", ".sav"}
REQUIRED = {
    "Lemm2": ("LEVELS/LEVEL000.DAT", "STYLES/CLASSIC.DAT", "VLEMMS.DAT", "MASKS.DAT",
              "INTERN.DAT", "FONT.DAT", "PANEL.DAT", "ICONS.DAT",
              "FRONTEND/GFXIFFS/MENU.IFF", "FRONTEND/SCREENS/MENU.DAT", "PROCESS.RKO", "VGA.RKO"),
    "LEM3CD": ("LEVELS/LEVEL001.DAT", "STYLES", "GRAPHICS"),
}


def ignored(directory, names):
    return [name for name in names if name == ".DS_Store" or name == "LEM3CD-2"
            or Path(name).suffix.lower() in EXCLUDED]


def copy_into_app(app_resources, source_gate=False):
    if app_resources.suffix != ".app" or app_resources.is_symlink():
        raise ValueError("Game data can only be copied into a local app bundle.")
    targets = [app_resources / "Ports" / name for name in REQUIRED] + [app_resources / "NeoLemmix"]
    if (app_resources / "Ports").is_symlink() or any(path.is_symlink() for path in targets):
        raise ValueError("Game-data destination must not be a link.")
    for target in targets:
        if target.exists():
            shutil.rmtree(target)

    # Only the explicit unsigned source gate may build without the local corpus.
    for name, required in REQUIRED.items():
        source = PORTS / name
        missing = [path for path in required if not (source / path).exists()]
        if missing:
            if source_gate:
                print(f"SKIP {name} data in the unsigned source-only gate.")
                continue
            raise ValueError(f"Missing {name} source data: {', '.join(missing)}")
        target = app_resources / "Ports" / name
        shutil.copytree(source, target, ignore=ignored)
        if name == "Lemm2":
            subprocess.run([sys.executable, str(ROOT / "Tools/Lemmings2Reference/prepare-assets.py"),
                            str(source), str(target)], check=True)

    if source_gate:
        if not (NEOLEMMIX / "manifest.json").is_file():
            print("SKIP NeoLemmix data in the unsigned source-only gate.")
            return
        shutil.copytree(NEOLEMMIX, app_resources / "NeoLemmix", ignore=shutil.ignore_patterns(".DS_Store"))
        return
    sys.path.insert(0, str(ROOT / "Tools/AlternativeAssets"))
    from neo_community import stage
    stage(app_resources)


def is_source_gate():
    return os.environ.get("IOS_SOURCE_GATE_ONLY") == "1" and os.environ.get("CODE_SIGNING_ALLOWED") == "NO"
