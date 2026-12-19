#!/usr/bin/env python3
"""Bundle offline version history and fallback credits for About."""
from html.parser import HTMLParser
from pathlib import Path
import json
import plistlib
import re
import shutil
import sys
import xml.etree.ElementTree as ET


class NotesText(HTMLParser):
    def __init__(self):
        super().__init__()
        self.parts = []
        self.hidden = 0

    def handle_starttag(self, tag, attrs):
        if tag in {"style", "script", "head"}:
            self.hidden += 1
        if not self.hidden:
            if tag in {"p", "h1", "h2", "h3", "h4", "ul"}:
                self.parts.append("\n\n")
            if tag in {"h1", "h2", "h3", "h4"}:
                self.parts.append("### ")
            if tag == "li":
                self.parts.append("\n- ")
            if tag == "br":
                self.parts.append("\n\n")

    def handle_endtag(self, tag):
        if tag in {"style", "script", "head"}:
            self.hidden -= 1
        if not self.hidden and tag in {"p", "h1", "h2", "h3", "h4", "ul"}:
            self.parts.append("\n\n")

    def handle_data(self, data):
        if not self.hidden:
            self.parts.append(data)


def release_body(notes):
    body = re.sub(r"(?m)^# .+\n?", "", notes.read_text(encoding="utf-8"))
    return re.sub(r"(?m)^(?:Build|Platform builds|Release base|Release commit):[^\n]*\n?", "", body).strip()


def lemmings_history(root):
    with (root / "Resources/Info.plist").open("rb") as source:
        info = plistlib.load(source)
    version, build = info["CFBundleShortVersionString"], info["CFBundleVersion"]
    notes = root / f"Documentation/ReleaseNotes-{version}-build{build}.md"
    # The installed build can precede publication of its feed entry.
    entries = {}
    if notes.is_file():
        entries[version, build] = release_body(notes)
    sparkle = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
    for item in ET.parse(root / "appcast.xml").findall("./channel/item"):
        version = item.findtext(sparkle + "shortVersionString") or item.findtext("title")
        build = item.findtext(sparkle + "version", "")
        if not version or (version, build) in entries:
            continue
        parser = NotesText()
        parser.feed(item.findtext("description", ""))
        parser.close()
        paragraphs = (p.strip() for p in "".join(parser.parts).split("\n\n"))
        metadata = ("Build:", "Platform builds:", "Release base:", "Release commit:")
        entries[version, build] = "\n\n".join(p for p in paragraphs if p and not p.startswith(metadata))
    for (version, build), body in entries.items():
        title = f"{version} · Build {build}" if build else version
        yield f"# {title}\n\n{body}"


def lemmix_history(root):
    profile = json.loads((root / "Resources/Publishing/ultimate-lemmix.json").read_bytes())
    version, build = profile["version"], profile["platforms"]["macos"]["build"]
    notes = root / f"Documentation/ReleaseNotes-UltimateLemmix-{version}-build{build}.md"
    yield f"# Ultimate Lemmix {version}\n\n{release_body(notes)}"

    def version_key(value):
        return tuple(map(int, value.split(".")))

    archive = (root / "Resources/About/UltimateLemmixHistory.md").read_text(encoding="utf-8")
    for section in re.split(r"(?m)(?=^# Ultimate Lemmix )", archive):
        if not section.strip():
            continue
        previous = section.splitlines()[0].removeprefix("# Ultimate Lemmix ")
        if version_key(previous) < version_key(version):
            yield section.strip()


def bundle(destination, root=None, *, lemmix=False):
    root = root or Path(__file__).resolve().parent.parent
    destination.mkdir(parents=True, exist_ok=True)
    entries = lemmix_history(root) if lemmix else lemmings_history(root)
    (destination / "VersionHistory.md").write_text("\n\n".join(entries) + "\n", encoding="utf-8")
    shutil.copyfile(root / "Resources/About/Heritage.md", destination / "Heritage.md")
    shutil.copyfile(root / "Tools/Telemetry/contributors.md", destination / "Contributors.md")


if __name__ == "__main__":
    bundle(Path(sys.argv[1]), lemmix="--lemmix" in sys.argv[2:])
