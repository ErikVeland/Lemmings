#!/usr/bin/env python3
"""Explicit full-update-only qualification when authentic shipped delta bases are unavailable."""
import argparse
import base64
import hashlib
import json
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile
from urllib.parse import unquote, urlparse
from xml.etree import ElementTree as ET
import zipfile

from automatic_updates import SPARKLE_NAMESPACE as NS, item_build, required_delta_items, validate_appcast

MODE = "full-update-only"
REASON = "approved-storage-cleanup-original-bases-unavailable"


def digest(path):
    h = hashlib.sha256()
    with Path(path).open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def strict_json(path):
    def unique(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                raise ValueError("Duplicate receipt key.")
            result[key] = value
        return result
    return json.loads(Path(path).read_text(), object_pairs_hook=unique)


def base_inventory(items, build):
    rows = []
    for item in required_delta_items(items, build):
        enclosure = item.find("enclosure")
        url = enclosure.get("url")
        name = Path(unquote(urlparse(url).path)).name
        if not re.fullmatch(r"UltimateLemmings-[0-9.]+-build[0-9]+\.zip", name):
            raise ValueError("The prior feed does not name a canonical full base ZIP.")
        length = enclosure.get("length", "")
        if not length.isdecimal() or int(length) <= 0:
            raise ValueError("The prior feed has an invalid base length.")
        rows.append({"build": item_build(item), "archive": name, "length": int(length), "url": url})
    return rows


def validate_receipt(receipt, prior, build, *, commit=None, check_missing=True):
    receipt = Path(receipt)
    if not receipt.is_file() or receipt.is_symlink():
        raise ValueError("An explicit regular audited missing-base receipt is required.")
    v = strict_json(receipt)
    required = {"schemaVersion", "mode", "reason", "sourceCommit", "targetBuild",
                "previousFeedSHA256", "missingBases", "searchedDirectories"}
    if set(v) != required or type(v["schemaVersion"]) is not int or v["schemaVersion"] != 1:
        raise ValueError("Unsupported or malformed full-only receipt schema.")
    if v["mode"] != MODE or v["reason"] != REASON or type(v["targetBuild"]) is not int or v["targetBuild"] != build:
        raise ValueError("The missing-base receipt is not for this explicit full-only build.")
    if not re.fullmatch("[0-9a-f]{40}", v["sourceCommit"]) or commit is not None and v["sourceCommit"] != commit:
        raise ValueError("The missing-base receipt does not match the frozen source commit.")
    if v["previousFeedSHA256"] != digest(prior):
        raise ValueError("The receipt does not match the exact prior feed.")
    validate_appcast(prior)
    items = ET.parse(prior).findall("./channel/item")
    if len({item_build(i) for i in items}) != len(items) or max(map(item_build, items)) >= build:
        raise ValueError("The new build must be greater than every published build.")
    expected = base_inventory(items, build)
    if not expected or v["missingBases"] != expected:
        raise ValueError("Receipt must enumerate all exact missing recent published bases, in order.")
    directories = v["searchedDirectories"]
    if not isinstance(directories, list) or not directories or not all(isinstance(i, str) for i in directories) or len(set(directories)) != len(directories):
        raise ValueError("Receipt needs audited search directories.")
    for name in directories:
        path = Path(name)
        if not path.is_absolute() or (check_missing and (path != path.resolve() or not path.is_dir())):
            raise ValueError("Receipt search directories must be existing absolute canonical paths.")
        if check_missing and any((path / row["archive"]).exists() for row in expected):
            raise ValueError("An exact named base is present in an audited search directory; full-only mode is not justified.")
    return v


def verify_feed(receipt, prior, feed, build, *, commit=None, directory=None, check_missing=True):
    v = validate_receipt(receipt, prior, build, commit=commit, check_missing=check_missing)
    validate_appcast(feed)
    old = ET.parse(prior).findall("./channel/item")
    new = ET.parse(feed).findall("./channel/item")
    matching = [i for i in new if item_build(i) == build]
    if len(matching) != 1 or len(new) != len(old) + 1:
        raise ValueError("A full-only feed must add precisely one new build.")
    if any(i.find(f"{{{NS}}}deltas") is not None for i in matching):
        raise ValueError("Full-only target must have no delta element at all.")
    if len(matching[0].findall("enclosure")) != 1:
        raise ValueError("Full-only target must have exactly one full enclosure.")
    # Canonical XML comparisons preserve every prior item and delta, including attributes,
    # signed URL, order and embedded notes. Insignificant surrounding indentation is ignored.
    def canonical(i):
        return ET.canonicalize(ET.tostring(i, encoding="unicode"), strip_text=False).strip()
    if [canonical(i) for i in new if item_build(i) != build] != [canonical(i) for i in old]:
        raise ValueError("Published feed history was changed or reordered.")
    if directory is not None:
        directory = Path(directory)
        if any(directory.glob("*.delta")):
            raise ValueError("Full-only staging must not contain any delta assets.")
        if any((directory / row["archive"]).exists() for row in v["missingBases"]):
            raise ValueError("Full-only staging contains a published base archive.")
    return matching[0]


def verify_published_historical(root, feed, audit_receipt, package_receipt):
    """Validate only an already-published full-only tip; never authorise a new upload.

    The private package source receipt can only originate from the full-only
    record path after actual Ed25519, extraction, signature, staple and
    Gatekeeper checks. Historical verification retains exact byte/hash bindings
    without requiring old missing directories or the giant archive forever.
    """
    root, feed = Path(root), Path(feed)
    audit, package = strict_json(audit_receipt), strict_json(package_receipt)
    if feed.read_bytes() != subprocess.check_output(["git","show","HEAD:appcast.xml"],cwd=root):
        raise ValueError("Historical full-only qualification requires the exact committed published feed bytes.")
    digest_pattern = r"[0-9a-f]{64}"
    commit = package.get("sourceCommit", "")
    if not re.fullmatch("[0-9a-f]{40}", commit) or audit.get("sourceCommit") != commit:
        raise ValueError("Historical full-only receipts do not identify one frozen release source.")
    if subprocess.run(["git","merge-base","--is-ancestor",commit,"HEAD"],cwd=root,
                      stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode:
        raise ValueError("Historical full-only source is not an ancestor of this checkout.")
    if (package.get("product"),package.get("platform"),package.get("channel"),package.get("updateMode")) != (
            "ultimate-lemmings","macos","sparkle",MODE):
        raise ValueError("Historical receipt must identify an actually qualified direct Mac full update.")
    if package.get("missingBaseReceiptSHA256") != digest(audit_receipt) or package.get("appcastSHA256") != digest(feed):
        raise ValueError("Historical receipt or exact published feed bytes differ from the qualified package.")
    if not re.fullmatch(digest_pattern, package.get("sha256","")):
        raise ValueError("Historical package receipt lacks a full ZIP SHA256.")
    build=package.get("build")
    version=package.get("version")
    if type(build) is not int or not isinstance(version,str) or not re.fullmatch(r"[0-9.]+",version):
        raise ValueError("Historical package version or build is malformed.")
    if package.get("archive") != f"UltimateLemmings-{version}-build{build}.zip":
        raise ValueError("Historical package is not the expected full update archive.")
    info=plistlib.loads(subprocess.check_output(["git","show",commit+":Resources/Info.plist"],cwd=root))
    if (info.get("CFBundleShortVersionString"),info.get("CFBundleVersion"),info.get("CFBundleIdentifier")) != (
            version,str(build),package.get("bundleID")):
        raise ValueError("Historical receipt app identity does not match the frozen source.")
    # Exact prior-feed bytes originate in the verified frozen source, never in a
    # caller-supplied replacement. Only the latest already-qualified feed is valid.
    with tempfile.TemporaryDirectory(prefix="historical-feed-") as t:
        prior=Path(t)/"previous.xml"
        prior.write_bytes(subprocess.check_output(["git","show",commit+":appcast.xml"],cwd=root))
        item=verify_feed(audit_receipt,prior,feed,build,commit=commit,check_missing=False)
    full=item.find("enclosure")
    expected_url=f"https://github.com/ErikVeland/Lemmings/releases/download/v{version}/{package['archive']}"
    if full.get("url") != expected_url or not full.get("length","").isdecimal() or int(full.get("length")) <= 0:
        raise ValueError("Historical full enclosure is not the expected public artifact.")
    if (item.findtext(f"{{{NS}}}shortVersionString") or full.get(f"{{{NS}}}shortVersionString")) != version:
        raise ValueError("Historical full enclosure version differs from source.")
    if f"Release commit: {commit}" not in (item.findtext("description") or ""):
        raise ValueError("Historical full enclosure notes lack the frozen source commit.")
    sig=base64.b64decode(full.get(f"{{{NS}}}edSignature",""),validate=True)
    if len(sig) != 64:
        raise ValueError("Historical full enclosure signature metadata is invalid.")
    return build


def verify_archive_identity(item, archive, version, build, expected_pubkey, bundle_id):
    archive = Path(archive)
    if not archive.is_file() or archive.is_symlink():
        raise ValueError("Full update must be a regular ZIP.")
    expected = f"UltimateLemmings-{version}-build{build}.zip"
    full = item.find("enclosure")
    prefix = f"https://github.com/ErikVeland/Lemmings/releases/download/v{version}/"
    if archive.name != expected or full.get("url") != prefix + expected or full.get("length") != str(archive.stat().st_size):
        raise ValueError("Full enclosure URL, archive name or length is wrong.")
    if (item.findtext(f"{{{NS}}}shortVersionString") or full.get(f"{{{NS}}}shortVersionString")) != version:
        raise ValueError("Full enclosure version differs from frozen source.")
    try:
        key = base64.b64decode(expected_pubkey, validate=True)
        signature = base64.b64decode(full.get(f"{{{NS}}}edSignature", ""), validate=True)
    except (ValueError, TypeError):
        raise ValueError("Malformed EdDSA public key or signature.") from None
    if len(key) != 32 or len(signature) != 64:
        raise ValueError("Malformed EdDSA public key or signature.")
    with zipfile.ZipFile(archive) as z:
        names = [n for n in z.namelist() if n.count("/") == 2 and n.endswith(".app/Contents/Info.plist")]
        if len(names) != 1:
            raise ValueError("Expected a single app Info.plist in full ZIP.")
        info = plistlib.loads(z.read(names[0]))
        if (info.get("CFBundleShortVersionString"), info.get("CFBundleVersion"),
            info.get("SUPublicEDKey"), info.get("CFBundleIdentifier")) != (version, str(build), expected_pubkey, bundle_id):
            raise ValueError("The full ZIP app identity, version or pinned Sparkle key differs from source.")
    return signature


def verify_full_archive(item, archive, version, build, expected_pubkey, bundle_id, scratch):
    """Actually verify Ed25519, then the exact extracted app's signature, staple and Gatekeeper."""
    signature = verify_archive_identity(item, archive, version, build, expected_pubkey, bundle_id)
    scratch = Path(scratch)
    if not scratch.is_absolute() or not scratch.is_dir():
        raise ValueError("Use an existing explicit absolute full-update verification scratch directory.")
    with zipfile.ZipFile(archive) as z:
        estimated = sum(i.file_size for i in z.infolist())
    if shutil.disk_usage(scratch).free < estimated + 1024**3:
        raise ValueError("Insufficient scratch space to independently verify the exact full ZIP.")
    with tempfile.TemporaryDirectory(prefix="full-update-only-", dir=scratch) as tmp:
        temp = Path(tmp)
        # CryptoKit verifies the full file with the pinned public key, never the private signing key.
        # A mapped Data avoids loading the entire multi-gigabyte archive into Python.
        verifier = Path(__file__).with_name("verify_sparkle_full.swift")
        subprocess.run(["xcrun", "swift", "-module-cache-path", str(temp / "module-cache"), str(verifier),
                        str(Path(archive).resolve()), expected_pubkey, base64.b64encode(signature).decode()],
                       check=True, stdout=subprocess.DEVNULL)
        extracted = temp / "extracted"
        extracted.mkdir()
        subprocess.run(["/usr/bin/ditto", "-x", "-k", str(Path(archive).resolve()), str(extracted)], check=True)
        apps = list(extracted.glob("*.app"))
        if len(apps) != 1 or apps[0].is_symlink():
            raise ValueError("Expected exactly one extracted genuine Mac application.")
        app = apps[0]
        subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", str(app)], check=True)
        subprocess.run(["xcrun", "stapler", "validate", str(app)], check=True)
        result = subprocess.run(["/usr/sbin/spctl", "--assess", "--type", "execute", "--verbose=4", str(app)],
                                check=True, capture_output=True, text=True)
        if "source=Notarized Developer ID" not in result.stdout + result.stderr:
            raise ValueError("Gatekeeper did not confirm Notarized Developer ID.")

def make_receipt(root, prior, build, output, search):
    root, prior, output = Path(root).resolve(), Path(prior).resolve(), Path(output)
    commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=root,text=True).strip()
    if prior.read_bytes() != subprocess.check_output(["git","show",commit+":appcast.xml"],cwd=root):
        raise ValueError("Audit must use exactly the frozen source's published prior feed.")
    validate_appcast(prior)
    paths = [Path(x).resolve() for x in search]
    traditional = [root / ".build/updates", *sorted((root / ".build").glob("release-*/updates"))]
    paths.extend(p.resolve() for p in traditional if p.is_dir())
    paths = sorted(set(paths))
    if not paths:
        raise ValueError("Specify actual existing search directories used for the missing-base audit.")
    data = {"schemaVersion": 1, "mode": MODE, "reason": REASON, "sourceCommit":commit, "targetBuild":build,
            "previousFeedSHA256":digest(prior), "missingBases":base_inventory(ET.parse(prior).findall("./channel/item"),build),
            "searchedDirectories":[str(x) for x in paths]}
    if output.exists():
        raise ValueError("Will not overwrite a missing-base receipt.")
    # Write and qualify atomically; rejected receipts are not left looking valid.
    with tempfile.TemporaryDirectory(prefix="receipt-check-",dir=output.parent) as t:
        provisional=Path(t)/"receipt.json"
        provisional.write_text(json.dumps(data,indent=2)+"\n")
        validate_receipt(provisional,prior,build,commit=commit)
        # Exclusive creation protects an existing audit from accidental overwrite.
        with output.open("x") as f:
            f.write(provisional.read_text())
    print(digest(output))


if __name__ == "__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root",type=Path)
    parser.add_argument("previous_feed",type=Path)
    parser.add_argument("build",type=int)
    parser.add_argument("output_receipt",type=Path)
    parser.add_argument("search_directory",type=Path,nargs="+")
    parser.add_argument("--confirm-approved-storage-cleanup",action="store_true",required=True,
                        help="Release owner confirmed unavailable original bases were removed during approved cleanup.")
    args=parser.parse_args()
    try:
        make_receipt(args.root,args.previous_feed,args.build,args.output_receipt,args.search_directory)
    except (OSError,ValueError,KeyError,subprocess.CalledProcessError) as e:
        parser.error(str(e))
