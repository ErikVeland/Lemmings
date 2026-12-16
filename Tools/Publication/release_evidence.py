"""Bind a public package to the product, remote revision and channel."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess


def pushed_source(root, manifest, product, platform, *, generated_feed=False):
    def git(*args):
        return subprocess.check_output(["git", *args], cwd=root, text=True,
            env={**os.environ, "GIT_TERMINAL_PROMPT": "0"}).strip()

    entry = manifest["editions"][product]
    if json.loads((root / "Product.json").read_text()).get("product") != product:
        raise ValueError("Use the working folder for " + product + ".")
    branch = git("branch", "--show-current")
    if branch and branch != entry["releaseBranch"]:
        raise ValueError("Publish from " + entry["releaseBranch"] + " or its pushed release tag.")
    paths = [".", ":(exclude)appcast.xml"] if generated_feed and product == "ultimate-lemmings" else ["."]
    if git("status", "--porcelain", "--untracked-files=all", "--", *paths):
        raise ValueError("Release packaging requires clean source. Commit and push the changes first.")
    commit = git("rev-parse", "HEAD")
    required = "refs/heads/" + entry["releaseBranch"]
    refs = [required]
    if not branch:
        for tag in git("tag", "--points-at", commit).splitlines():
            refs.extend(["refs/tags/" + tag, "refs/tags/" + tag + "^{}"])
    remote = {ref: sha for sha, ref in (line.split() for line in git("ls-remote", "origin", *refs).splitlines())}
    tip = remote.get(required)
    if not tip or (branch and tip != commit) or (not branch and (
            not any(remote.get(tag) == commit for tag in refs[1:]) or
            subprocess.run(["git", "merge-base", "--is-ancestor", commit, tip], cwd=root).returncode)):
        raise ValueError("The revision is unverified on origin. Fetch the product branch and check the pushed commit or tag.")
    profile = entry["platforms"][platform]
    channel = "app-store" if product == "ultimate-lemmix" else ("sparkle" if platform == "macos" else "sideload")
    return {"sourceCommit": commit, "product": product, "platform": platform,
            "channel": channel,
            "version": entry["version"], "build": profile["build"], "bundleID": profile["bundleIdentifier"]}


def digest(path):
    value = hashlib.sha256()
    if path.is_dir():
        for item in sorted(path.rglob("*")):
            if item.is_symlink():
                content = ["link", os.readlink(item)]
            elif item.is_file():
                content = ["file", digest(item)]
            else:
                continue
            value.update(json.dumps([item.relative_to(path).as_posix(), *content]).encode())
    else:
        with path.open("rb") as stream:
            for block in iter(lambda: stream.read(1024 * 1024), b""):
                value.update(block)
    return value.hexdigest()


def receipt_path(archive):
    return archive.with_name(archive.name + ".source.json")


def record(archive, source):
    receipt = {**source, "archive": archive.name, "sha256": digest(archive)}
    receipt_path(archive).write_text(json.dumps(receipt, indent=2) + "\n")
    return receipt


def verify(archive, source):
    receipt = json.loads(receipt_path(archive).read_text())
    if receipt != {**source, "archive": archive.name, "sha256": digest(archive)}:
        raise ValueError("The package differs from the release receipt. Rebuild from the pushed revision.")
    return receipt


if __name__ == "__main__":
    from publication import ROOT, load_manifest

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["check", "record", "verify"])
    parser.add_argument("commit")
    parser.add_argument("archives", type=Path, nargs="*")
    parser.add_argument("--feed", type=Path)
    args = parser.parse_args()
    try:
        source = pushed_source(ROOT, load_manifest(ROOT), "ultimate-lemmings", "macos",
                               generated_feed=args.action != "check")
        if source["sourceCommit"] != args.commit:
            raise ValueError("The source commit changed. Check the release inputs.")
        if args.action != "check":
            if not args.feed or len(args.archives) != 2:
                parser.error("Supply the full and slim packages and the signed feed.")
            source["appcastSHA256"] = digest(args.feed)
        for package in args.archives:
            (record if args.action == "record" else verify)(package, source)
    except (OSError, KeyError, ValueError, subprocess.CalledProcessError) as error:
        parser.error(str(error))
