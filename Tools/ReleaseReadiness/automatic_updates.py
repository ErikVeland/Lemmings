#!/usr/bin/env python3
"""Validate the data-independent application update release inputs."""

import argparse
import base64
from hashlib import sha256
from io import BytesIO
import json
from pathlib import Path
import plistlib
import re
import subprocess
from urllib.parse import urlparse
from xml.etree import ElementTree


SPARKLE_NAMESPACE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
SPARKLE_VERSION = "2.7.3"
DELTA_BASE_COUNT = 5
RELEASE_VERSION_PATTERN = re.compile(r"(?:1\.[789]|[23]\.\d+)(?:\.\d+)?")
REQUIRED_SCRIPTS = (
    "Scripts/ensure-sparkle.sh",
    "Scripts/generate-appcast.sh",
    "Scripts/publish-github-release.sh",
    "Scripts/check-release-inputs.sh",
    "Scripts/verify-developer-id-signature.py",
)


def _https_url(value, name):
    if not isinstance(value, str):
        raise ValueError(f"{name} must be a string.")
    parsed = urlparse(value)
    if parsed.scheme != "https" or not parsed.netloc or parsed.username or parsed.password:
        raise ValueError(f"{name} must be an HTTPS URL without credentials.")


def validate_info_plist(path):
    with Path(path).open("rb") as source:
        info = plistlib.load(source)
    version = info.get("CFBundleShortVersionString")
    build = info.get("CFBundleVersion")
    if not isinstance(version, str) or not RELEASE_VERSION_PATTERN.fullmatch(version):
        raise ValueError("Info.plist must identify a supported 1.7–1.9, 2.x or 3.x application.")
    if not isinstance(build, str) or not re.fullmatch(r"\d+", build):
        raise ValueError("Info.plist must contain a numeric build number.")
    if info.get("LSApplicationCategoryType") != "public.app-category.games":
        raise ValueError("LSApplicationCategoryType must identify the app as a game.")
    for key in ("LSSupportsGameMode", "GCSupportsGameMode"):
        if info.get(key) is not True:
            raise ValueError(f"{key} must be true.")
    _https_url(info.get("SUFeedURL"), "SUFeedURL")
    public_key = info.get("SUPublicEDKey")
    if not isinstance(public_key, str):
        raise ValueError("SUPublicEDKey is missing.")
    try:
        if len(base64.b64decode(public_key, validate=True)) != 32:
            raise ValueError
    except (ValueError, TypeError):
        raise ValueError("SUPublicEDKey must contain a base64 Ed25519 public key.")
    for key in ("SUEnableAutomaticChecks", "SUVerifyUpdateBeforeExtraction"):
        if info.get(key) is not True:
            raise ValueError(f"{key} must be true.")
    # Automatic updates show bundled notes on the next launch.
    for key in ("SUAutomaticallyUpdate", "SUAllowsAutomaticUpdates"):
        if info.get(key) is not True:
            raise ValueError(f"{key} must be true.")
    if not isinstance(info.get("SUScheduledCheckInterval"), int) or info["SUScheduledCheckInterval"] < 3600:
        raise ValueError("SUScheduledCheckInterval must be at least one hour.")
    return version, build


def item_build(item):
    enclosure = item.find("enclosure")
    return int(item.findtext(f"{{{SPARKLE_NAMESPACE}}}version") or enclosure.get(
        f"{{{SPARKLE_NAMESPACE}}}version"))


def required_delta_items(items, build):
    return sorted((item for item in items if item_build(item) < build),
                  key=item_build, reverse=True)[:DELTA_BASE_COUNT]


def validate_delta_coverage(items, build):
    matches = [item for item in items if item_build(item) == build]
    if len(matches) != 1:
        raise ValueError("The feed needs exactly one entry for the target build.")
    bases = {int(delta.get(f"{{{SPARKLE_NAMESPACE}}}deltaFrom")) for delta in
             matches[0].findall(f"{{{SPARKLE_NAMESPACE}}}deltas/enclosure")}
    missing = [str(item_build(item)) for item in required_delta_items(items, build)
               if item_build(item) not in bases]
    if missing:
        raise ValueError("Missing deltas from recent shipped builds: " + ", ".join(missing) + ".")


def validate_appcast(path, allow_empty=False, expected_release=None, allow_stale_release=False,
                     require_delta_coverage=False):
    root = ElementTree.parse(path).getroot()
    if root.tag != "rss":
        raise ValueError("The appcast root must be rss.")
    channel = root.find("channel")
    if channel is None:
        raise ValueError("The appcast must contain a channel.")
    items = channel.findall("item")
    if not items:
        if allow_empty:
            return 0
        raise ValueError("The release appcast must contain an update item.")
    for item in items:
        enclosure = item.find("enclosure")
        if enclosure is None:
            raise ValueError("Every appcast item must contain an enclosure.")
        _https_url(enclosure.get("url"), "appcast enclosure URL")
        if not enclosure.get(f"{{{SPARKLE_NAMESPACE}}}edSignature"):
            raise ValueError("Every appcast enclosure needs sparkle:edSignature.")
        for attribute in ("version", "shortVersionString"):
            tag = f"{{{SPARKLE_NAMESPACE}}}{attribute}"
            if item.find(tag) is None and not enclosure.get(tag):
                raise ValueError(f"Every appcast item needs sparkle:{attribute}.")
        delta_bases = set()
        for delta in item.findall(f"{{{SPARKLE_NAMESPACE}}}deltas/enclosure"):
            _https_url(delta.get("url"), "delta enclosure URL")
            if not delta.get(f"{{{SPARKLE_NAMESPACE}}}edSignature"):
                raise ValueError("Every delta enclosure needs sparkle:edSignature.")
            base = delta.get(f"{{{SPARKLE_NAMESPACE}}}deltaFrom", "")
            target = item.findtext(f"{{{SPARKLE_NAMESPACE}}}version") or enclosure.get(
                f"{{{SPARKLE_NAMESPACE}}}version", "")
            if not base.isdigit() or not target.isdigit() or int(base) >= int(target):
                raise ValueError("Delta base must be an older numeric build.")
            if base in delta_bases:
                raise ValueError("Duplicate delta base in appcast item.")
            delta_bases.add(base)
            length = delta.get("length", "")
            if not length.isdigit() or int(length) <= 0:
                raise ValueError("Delta enclosure needs a positive length.")
    if require_delta_coverage:
        validate_delta_coverage(items, max(item_build(item) for item in items))
    if expected_release is not None:
        releases = []
        for item in items:
            enclosure = item.find("enclosure")
            values = []
            for attribute in ("shortVersionString", "version"):
                tag = f"{{{SPARKLE_NAMESPACE}}}{attribute}"
                value = item.findtext(tag) or enclosure.get(tag)
                values.append(value)
            if not re.fullmatch(r"\d+", values[1] or ""):
                raise ValueError("Release appcast build numbers must be numeric.")
            releases.append(tuple(values))
        latest = max(releases, key=lambda release: int(release[1]))
        def release_key(release):
            version_parts = tuple(int(part) for part in release[0].split("."))
            return version_parts + (0,) * (3 - len(version_parts)) + (int(release[1]),)

        if latest != expected_release and (
                not allow_stale_release or release_key(latest) > release_key(expected_release)):
            raise ValueError(
                f"Newest appcast release {latest} does not match application {expected_release}.")
    return len(items)


def published_release_for_checkout(root, candidate):
    items = ElementTree.parse(root / "appcast.xml").findall("./channel/item")
    if not items:
        return candidate
    newest = max(items, key=item_build)
    if item_build(newest) <= int(candidate[1]):
        return candidate
    match = re.search(r"<!-- Release commit: ([0-9a-f]{40}) -->", newest.findtext("description", ""))
    if not match:
        raise ValueError("A feed ahead of this checkout needs its published release commit.")
    result = subprocess.run(["git", "show", match[1] + ":Resources/Info.plist"], cwd=root, capture_output=True)
    if result.returncode:
        raise ValueError("The published release commit is unavailable. Fetch the release history for this source check.")
    published = plistlib.loads(result.stdout)
    return published["CFBundleShortVersionString"], published["CFBundleVersion"]


# One already-published, source-bound full-only release. This is not an
# option for new release preparation or for the archive publication gate.
PUBLISHED_B132_RECEIPT_SHA256 = "ae10b10967b5e9ec7c307a12325358f783d04b31c666198f6971c4a54a36db23"
PUBLISHED_B132_COMMIT = "1b9f7e1a507aa7ad5d7acc31fd59b6db07d5f90d"


def verify_published_b132_history(root, feed):
    """Verify the exact historical feed and source; never qualify a new archive."""
    root, feed = Path(root), Path(feed)
    receipt_path = root / "Tools/ReleaseReadiness/published-b132-full-update.json"
    if not receipt_path.is_file() or receipt_path.is_symlink():
        raise ValueError("The reviewed historical b132 qualification receipt is missing.")
    data = receipt_path.read_bytes()
    if sha256(data).hexdigest() != PUBLISHED_B132_RECEIPT_SHA256:
        raise ValueError("The historical b132 qualification receipt changed.")
    receipt = json.loads(data)
    evidence = receipt["sourceEvidence"]
    if (receipt["schemaVersion"], receipt["tag"], evidence["version"], evidence["build"],
            evidence["sourceCommit"], evidence["updateMode"]) != (
            1, "v3.6", "3.6", 132, PUBLISHED_B132_COMMIT, "full-update-only"):
        raise ValueError("The qualification is only for the published b132 full update.")
    if sha256((json.dumps(evidence, indent=2) + "\n").encode()).hexdigest() != receipt["sourceEvidenceSHA256"]:
        raise ValueError("The original source evidence identity changed.")
    if sha256(feed.read_bytes()).hexdigest() != evidence["appcastSHA256"]:
        raise ValueError("The published historical b132 feed differs from the reviewed bytes.")
    tag = subprocess.run(["git", "rev-parse", "refs/tags/v3.6^{commit}"], cwd=root, capture_output=True,
                         text=True)
    if tag.returncode or tag.stdout.strip() != PUBLISHED_B132_COMMIT:
        raise ValueError("The exact published v3.6 source tag is unavailable.")
    def source_file(name):
        result = subprocess.run(["git", "show", PUBLISHED_B132_COMMIT + ":" + name],
                                cwd=root, capture_output=True)
        if result.returncode:
            raise ValueError("The published b132 source history is unavailable.")
        return result.stdout
    info = plistlib.loads(source_file("Resources/Info.plist"))
    if (info["CFBundleShortVersionString"], info["CFBundleVersion"], info["CFBundleIdentifier"]) != (
            "3.6", "132", evidence["bundleID"]):
        raise ValueError("The published b132 source identity changed.")
    prior = source_file("appcast.xml")
    if sha256(prior).hexdigest() != receipt["previousFeedSHA256"]:
        raise ValueError("The previous signed feed does not match the historical receipt.")
    validate_appcast(BytesIO(prior), expected_release=("3.5", "131"), require_delta_coverage=True)
    validate_appcast(feed, expected_release=("3.6", "132"))
    old_items = ElementTree.fromstring(prior).findall("./channel/item")
    items = ElementTree.parse(feed).findall("./channel/item")
    matching = [item for item in items if item_build(item) == 132]
    if len(matching) != 1 or len(items) != len(old_items) + 1:
        raise ValueError("The historical full-only feed may add only b132.")
    def canonical(item):
        return ElementTree.canonicalize(ElementTree.tostring(item, encoding="unicode")).strip()
    if [canonical(item) for item in items if item_build(item) != 132] != [canonical(item) for item in old_items]:
        raise ValueError("Earlier published feed items or deltas changed.")
    if [item_build(item) for item in required_delta_items(items, 132)] != receipt["missingBuilds"]:
        raise ValueError("The missing historical delta bases do not match the reviewed receipt.")
    item = matching[0]
    if item.find(f"{{{SPARKLE_NAMESPACE}}}deltas") is not None or len(item.findall("enclosure")) != 1:
        raise ValueError("The historical qualification covers exactly one full b132 enclosure.")
    enclosure = item.find("enclosure")
    expected = receipt["fullEnclosure"]
    signature = enclosure.get(f"{{{SPARKLE_NAMESPACE}}}edSignature")
    if (enclosure.get("url"), enclosure.get("length"), signature) != (
            expected["url"], str(expected["length"]), expected["edSignature"]):
        raise ValueError("The historical b132 enclosure changed.")
    if len(base64.b64decode(signature, validate=True)) != 64:
        raise ValueError("The historical b132 Ed25519 signature is invalid.")
    if f"<!-- Release commit: {PUBLISHED_B132_COMMIT} -->" not in item.findtext("description", ""):
        raise ValueError("The historical b132 release source evidence changed.")


def validate_repository(root, allow_empty=False, allow_stale_release=False, verify_published_source=False):
    root = Path(root)
    version, build = validate_info_plist(root / "Resources/Info.plist")
    package = (root / "Package.swift").read_text()
    if f'exact: "{SPARKLE_VERSION}"' not in package:
        raise ValueError(f"Package.swift must pin Sparkle {SPARKLE_VERSION}.")
    resolved = root / "Package.resolved"
    if not resolved.is_file() or SPARKLE_VERSION not in resolved.read_text():
        raise ValueError(f"Package.resolved must contain Sparkle {SPARKLE_VERSION}.")
    for relative in REQUIRED_SCRIPTS:
        path = root / relative
        if not path.is_file() or not path.stat().st_mode & 0o111:
            raise ValueError(f"Required release script is not executable: {relative}")
    candidate = (version, build)
    expected = published_release_for_checkout(root, candidate) if verify_published_source else candidate
    # Only an older source checkout inspecting the already-published exact
    # b132 tip may use this historical receipt. A new candidate still needs
    # its own full delta coverage (or the separately qualified release lane).
    historical_b132 = (verify_published_source and expected == ("3.6", "132")
                       and int(candidate[1]) < 132
                       and (root / "Tools/ReleaseReadiness/published-b132-full-update.json").is_file())
    if historical_b132:
        verify_published_b132_history(root, root / "appcast.xml")
    items = validate_appcast(root / "appcast.xml", allow_empty=allow_empty,
                             expected_release=expected,
                             allow_stale_release=allow_stale_release and expected == candidate,
                             require_delta_coverage=not historical_b132)
    return version, build, items


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--allow-empty-appcast", action="store_true")
    parser.add_argument("--allow-stale-appcast", action="store_true")
    args = parser.parse_args()
    version, build, items = validate_repository(
        args.root, args.allow_empty_appcast, args.allow_stale_appcast)
    print(f"PASS {version} update inputs: version {version}, build {build}, appcast items {items}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, ElementTree.ParseError) as error:
        print(f"FAILED: {error}")
        raise SystemExit(1)
