"""Run unsigned iOS source checks using the product selected by this checkout."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

from publication import ROOT, guard_product_branch, load_manifest, preflight_runtime


STORE_CASES = (
    "LaunchTests/testFirstPlayerStartsLevelAndReturnsHomeOnRelaunch",
    "LaunchTests/testHomeAndAboutOpenTheSameSupportPage",
    "LaunchTests/testReturningPlayerSeesHomeBeforeGameFilesAreReady",
    "MobileCoreIOSSmokeTests/testGameDataOffersSeparateImportRoutes",
    "MobileCoreIOSSmokeTests/testLayoutTouchAndLifecycleContractsOnIOS",
    "MobileCoreIOSSmokeTests/testLemmings3AccessibleAssignmentOpensNativeDirectionPicker",
)


def verify_store_results(result):
    """Require a passing result for each selected case, including on retries."""
    remaining = set(STORE_CASES)
    nodes = list(result.get("testNodes", []))
    while nodes:
        node = nodes.pop()
        nodes.extend(node.get("children", []))
        if node.get("nodeType") != "Test Case":
            continue
        identifier = node.get("nodeIdentifier", "").removesuffix("()")
        case = "/".join(identifier.split("/")[-2:])
        if case in STORE_CASES:
            if node.get("result") != "Passed":
                raise ValueError(f"The Store check did not pass. See {case} in the result bundle.")
            remaining.discard(case)
    if remaining:
        raise ValueError("Missing Store checks. Run " + ", ".join(sorted(remaining)))


def verify_store_starter(files):
    sys.path.insert(0, str(ROOT / "Tools/AlternativeAssets"))
    from neo_starter import verify_starter
    if not any(name.startswith("NeoLemmix/levels/") and name.endswith(".nxlv") for name in files) or any(
            name.startswith("Ports/") for name in files):
        raise ValueError("The Store check requires the pinned NeoLemmix starter.")
    verify_starter(files, require_community=True)


def report_inventory(directory, *, candidate=False):
    files = {p.relative_to(directory).as_posix(): p.read_bytes()
             for p in directory.rglob("*") if p.is_file() and p.name != "ultimate-lemmix-resource-receipt.json"}
    verify_store_starter(files)
    if candidate:
        from sequel_packs import verify_packaged
        verify_packaged(files)
    rows = sorted((path, hashlib.sha256(data).hexdigest()) for path, data in files.items())
    print(json.dumps({
        "inventory": "candidate" if candidate else "Store launch",
        "files": len(files),
        "neoLevels": sum(p.startswith("NeoLemmix/levels/") and p.endswith(".nxlv") for p in files),
        "sequelPacks": sum(p.startswith("SequelFanPacks/") and p != "SequelFanPacks/catalogue.json" for p in files),
        "sha256": hashlib.sha256(json.dumps(rows, separators=(",", ":")).encode()).hexdigest(),
    }, sort_keys=True))


def check_candidate_inventory(directory):
    sys.path.insert(0, str(ROOT / "Tools/AlternativeAssets"))
    import neo_community
    import sequel_packs
    neo_community.stage(directory)
    sequel_packs.stage(directory)
    report_inventory(directory, candidate=True)


def project_for(root, expected=None):
    edition = json.loads((root / "Product.json").read_text())["product"]
    if expected and edition != expected:
        raise ValueError(f"This check requires the {expected} product checkout.")
    manifest = load_manifest(root)
    guard_product_branch(root, manifest, edition)
    return edition, manifest["editions"][edition]["platforms"]["ios"]


def prepare_fixture(directory, *, store=False):
    sys.path.insert(0, str(ROOT / "Tools/AlternativeAssets"))
    from prepare_lemmix_base import prepare_about
    from prepare_open_starter import resources
    sys.path.insert(0, str(ROOT / "Tools/LoadingIntros"))
    from loading_intro_resources import resources as loading_intro_resources

    if store:
        from fan_catalogue import resources as catalogue
        files = catalogue()
        verify_store_starter(files)
    else:
        files = {"Ports/ultimate_lemmix_starter/" + name: data for name, data in resources().items()}
    files.update(loading_intro_resources())
    bundle = ROOT / "Sources/NxlvKit/Resources/Localization.bundle"
    files.update({str(p.relative_to(bundle.parent)): p.read_bytes() for p in bundle.rglob("*") if p.is_file()})
    prepare_about(directory)
    files.update({str(p.relative_to(directory)): p.read_bytes() for p in (directory / "About").glob("*.md")})
    rows = []
    for name, data in sorted(files.items()):
        path = directory / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        rows.append({"path": name, "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()})
    manifest = {"schemaVersion": 1, "kind": "ultimate-lemmix-ios-source-fixture", "files": rows}
    (directory / "ultimate-lemmix-mobile-resources.json").write_text(json.dumps(manifest))


def build_command(edition, profile, stage, fixture, device=None, result_bundle=None, *, store=False):
    target = profile["appTarget"]
    command = ["xcodebuild", "-project", profile["project"]]
    if stage == "ui":
        command += ["test", "-scheme", profile["scheme"], "-destination", "platform=iOS Simulator,id=" + device,
                    "-parallel-testing-enabled", "NO", "-resultBundlePath", result_bundle]
        cases = STORE_CASES if store else ("MobileCoreIOSSmokeTests",)
        command.extend(f"-only-testing:{target}UITests/{case}" for case in cases)
    else:
        simulator = stage != "device"
        build_dir = str(ROOT / ".build" / (target + "-" + stage))
        command += ["-quiet", "-target", target + "UITests" if stage == "debug" else target,
                    "-configuration", "Debug" if stage == "debug" else "Release",
                    "-sdk", "iphonesimulator" if simulator else "iphoneos",
                    "-clonedSourcePackagesDirPath", str(ROOT / ".build/ios-packages"),
                    "OBJROOT=" + build_dir + "/obj", "SYMROOT=" + build_dir + "/products", "build"]
        if simulator:
            command.append("ONLY_ACTIVE_ARCH=NO")
    if edition == "ultimate-lemmix":
        command += ["-xcconfig", "Apps/UltimateLemmixSupport/Store.xcconfig",
                    "ULTIMATE_LEMMIX_RESOURCES_DIR=" + str(fixture)]
        if store and os.environ.get("ULTIMATE_LEMMIX_FAN_RUNTIME"):
            command.append("ULTIMATE_LEMMIX_FAN_RUNTIME=" + os.environ["ULTIMATE_LEMMIX_FAN_RUNTIME"])
    return command + ["CODE_SIGNING_ALLOWED=NO", "IOS_SOURCE_GATE_ONLY=1"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", choices=["project", "inventory", "debug", "release", "device", "ui"])
    parser.add_argument("--store", action="store_true", help="Require the Lemmix product, Store starter and launch cases.")
    parser.add_argument("--device")
    parser.add_argument("--result-bundle")
    parser.add_argument("--without-asset-catalogue", action="store_true")
    args = parser.parse_args()
    if args.stage == "ui" and not (args.device and args.result_bundle):
        parser.error("UI tests require a simulator identifier and a result bundle.")
    if args.stage == "inventory":
        if args.store:
            parser.error("Run the inventory check in the candidate checkout without --store.")
        with tempfile.TemporaryDirectory(prefix="ios-candidate-inventory-") as path:
            check_candidate_inventory(Path(path))
        return 0
    edition, profile = project_for(ROOT, expected="ultimate-lemmix" if args.store else None)
    if args.stage == "project":
        print(profile["project"])
        return 0
    with tempfile.TemporaryDirectory(prefix="ios-source-resources-") as path:
        fixture = Path(path)
        if args.store:
            try:
                os.environ["ULTIMATE_LEMMIX_FAN_RUNTIME"] = str(preflight_runtime(ROOT))
            except ValueError as error:
                parser.exit(2, str(error) + "\n")
        if edition == "ultimate-lemmix":
            prepare_fixture(fixture, store=args.store)
        command = build_command(edition, profile, args.stage, fixture, args.device, args.result_bundle, store=args.store)
        if args.without_asset_catalogue:
            command.append("EXCLUDED_SOURCE_FILE_NAMES=Assets.xcassets")
        if args.stage == "ui":
            command = [sys.executable, "Tools/UITestRunner/run.py", *command]
        run = subprocess.run(command, cwd=ROOT, env={**os.environ, "LEMMINGS_TEST_AUDIO": "muted",
                                                   "LEMMINGS_TEST_WINDOWS": "offscreen"})
        if run.returncode == 0 and args.stage == "ui" and args.store:
            result = subprocess.check_output(["xcrun", "xcresulttool", "get", "test-results", "tests",
                                              "--path", args.result_bundle, "--format", "json"])
            verify_store_results(json.loads(result))
        return run.returncode


if __name__ == "__main__":
    sys.exit(main())
