"""Check the Mac update destination before GitHub receives any files."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
from urllib.parse import quote
from xml.etree import ElementTree

from release_evidence import digest, receipt_path


ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "Tools/ReleaseReadiness"))
from automatic_updates import SPARKLE_NAMESPACE, item_build


REPOSITORY = "ErikVeland/Lemmings"


def verify_destination(repository, tag, version, build, feed, update, deltas):
    receipt = json.loads(receipt_path(update).read_text())
    if (version, build, digest(feed)) != (receipt["version"], receipt["build"], receipt["appcastSHA256"]):
        raise ValueError("The version, build or feed differs from the package receipt.")
    if repository != REPOSITORY or tag != "v" + version:
        raise ValueError(f"Publish v{version} to {REPOSITORY}.")
    items = ElementTree.parse(feed).findall("./channel/item")
    item, = [item for item in items if item_build(item) == build]
    enclosures = item.findall("enclosure") + item.findall(f"{{{SPARKLE_NAMESPACE}}}deltas/enclosure")
    prefix = f"https://github.com/{repository}/releases/download/{tag}/"
    if [row.get("url") for row in enclosures] != [prefix + quote(path.name) for path in [update, *deltas]]:
        raise ValueError("The update or delta URL differs from the GitHub release destination.")


def github(path, *options):
    return subprocess.check_output(
        ["gh", "api", f"repos/{REPOSITORY}/{path}", *options], text=True
    ).strip()


def verify_tag(tag, commit, required):
    # The matching-refs endpoint can also return tags that share a prefix.
    result = github(f"git/matching-refs/tags/{tag}", "--paginate", "--jq",
                    f'.[] | select(.ref == "refs/tags/{tag}") | .object')
    if not result:
        if required:
            raise ValueError("The GitHub release has no matching tag.")
        return
    target = json.loads(result)
    if target["type"] == "tag":
        target = json.loads(github("git/tags/" + target["sha"]))["object"]
    if target["type"] != "commit" or target["sha"] != commit:
        raise ValueError("The GitHub tag points to a different release commit.")


def verify_feed_base(commit):
    # The frozen commit contains the feed before Sparkle added this update.
    base = subprocess.check_output(
        ["git", "rev-parse", "--verify", commit + ":appcast.xml"], cwd=ROOT, text=True
    ).strip()
    if github("contents/appcast.xml?ref=main", "--jq", ".sha") != base:
        raise ValueError("The published appcast changed. Sync the feed and rebuild the release.")
    return base


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--require-tag", action="store_true")
    parser.add_argument("repository")
    parser.add_argument("tag")
    parser.add_argument("version")
    parser.add_argument("build", type=int)
    parser.add_argument("commit")
    parser.add_argument("feed", type=Path)
    parser.add_argument("update", type=Path)
    parser.add_argument("deltas", nargs="*", type=Path)
    args = parser.parse_args()
    try:
        verify_destination(args.repository, args.tag, args.version, args.build, args.feed, args.update, args.deltas)
        verify_tag(args.tag, args.commit, args.require_tag)
        print(verify_feed_base(args.commit))
    except (ValueError, KeyError, OSError, subprocess.CalledProcessError, ElementTree.ParseError) as error:
        parser.error(str(error))
