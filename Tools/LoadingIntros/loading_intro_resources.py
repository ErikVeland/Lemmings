import argparse
import hashlib
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "Resources/LoadingIntros"
MAXIMUM_MODULE_BYTES = 128 * 1024
METADATA_RANGES = [(0, 20)] + [(20 + index * 30, 22) for index in range(31)]


def musical_data(data):
    if len(data) < 1084:
        raise ValueError("The loading-intro MOD is too short.")
    result = bytearray(data)
    for offset, length in METADATA_RANGES:
        result[offset:offset + length] = bytes(length)
    return bytes(result)


def sanitise_metadata(data, title, composer):
    title_bytes = title.encode("ascii")
    composer_bytes = composer.encode("ascii")
    if not 1 <= len(title_bytes) <= 20 or not 1 <= len(composer_bytes) <= 22:
        raise ValueError("The loading-intro title or composer exceeds its metadata field.")
    if any(value < 32 or value > 126 for value in title_bytes + composer_bytes):
        raise ValueError("The loading-intro attribution must contain printable text.")
    result = bytearray(musical_data(data))
    result[0:20] = title_bytes.ljust(20, b"\0")
    result[20:42] = composer_bytes.ljust(22, b"\0")
    return bytes(result)


def resources(source=SOURCE):
    source = Path(source)
    if source.is_symlink() or not source.is_dir():
        raise ValueError("The loading-intro collection is missing or linked.")
    manifest_path = source / "manifest.json"
    if manifest_path.is_symlink():
        raise ValueError("The loading-intro manifest must not be a link.")
    manifest_data = manifest_path.read_bytes()
    manifest = json.loads(manifest_data)
    if (manifest.get("schemaVersion") != 1 or manifest.get("kind") != "original-amiga-cracktro-modules"
            or len(manifest.get("files", [])) != 11):
        raise ValueError("The original 11-module loading-intro manifest is invalid.")
    sanitised = {row["name"] for row in manifest["files"] if "sanitisedMetadata" in row}
    recorded = {row["name"] for row in manifest.get("metadataSanitisation", {}).get("files", [])}
    if (sanitised != recorded or manifest["source"]["restoredBytesUnchanged"] != (not sanitised)
            or manifest["source"].get("musicalDataUnchanged") is not True):
        raise ValueError("The loading-intro metadata sanitisation record is inconsistent.")
    result = {"LoadingIntros/manifest.json": manifest_data}
    rows = [(row, True) for row in manifest["files"]] + [(manifest["credits"], False)]
    names = {"manifest.json"}
    for row, is_module in rows:
        name = row["name"]
        if (not name or Path(name).name != name or "\\" in name or name in names
                or any(ord(char) < 32 for char in name)):
            raise ValueError("A loading-intro resource name is unsafe or repeated.")
        names.add(name)
        path = source / name
        if path.is_symlink() or not path.is_file():
            raise ValueError("A loading-intro resource is missing or linked: " + name)
        data = path.read_bytes()
        if len(data) != row["bytes"] or hashlib.sha256(data).hexdigest() != row["sha256"]:
            raise ValueError("A loading-intro resource differs from the reviewed collection: " + name)
        if is_module:
            if (path.suffix.lower() != ".mod" or not 1084 <= len(data) <= MAXIMUM_MODULE_BYTES
                    or data[1080:1084] not in (b"M.K.", b"M!K!", b"FLT4", b"4CHN")):
                raise ValueError("A loading-intro file is not a supported four-channel MOD: " + name)
            original_hash = row.get("originalSHA256", "")
            if (len(original_hash) != 64 or any(char not in "0123456789abcdef" for char in original_hash)
                    or not row.get("credit")):
                raise ValueError("A loading-intro file has lost its original release provenance: " + name)
            if hashlib.sha256(musical_data(data)).hexdigest() != row["musicalDataSHA256"]:
                raise ValueError("A loading-intro file changed musical data outside its text metadata: " + name)
            metadata = row.get("sanitisedMetadata")
            if metadata is not None:
                if data != sanitise_metadata(data, metadata["title"], metadata["composer"]):
                    raise ValueError("A loading-intro file contains unexpected text metadata: " + name)
            elif row["sha256"] != row["originalSHA256"]:
                raise ValueError("An original loading-intro file changed without a sanitisation record: " + name)
        result["LoadingIntros/" + name] = data
    if {path.name for path in source.iterdir()} != names:
        raise ValueError("The loading-intro collection contains unexpected resources.")
    return result


def verify_packaged(files):
    expected = resources()
    actual = {name: data for name, data in files.items() if name.startswith("LoadingIntros/")}
    if actual != expected:
        raise ValueError("The app must contain all 11 reviewed loading-intro MODs and their credits. Prepare its resources again.")


def copy_into(destination):
    destination = Path(destination)
    folder = destination / "LoadingIntros"
    if destination.is_symlink() or folder.is_symlink():
        raise ValueError("The loading-intro destination must not be a link.")
    files = resources()
    for name, data in files.items():
        target = destination / name
        if target.is_symlink():
            raise ValueError("A loading-intro destination file must not be a link.")
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
    verify_packaged({"LoadingIntros/" + path.name: path.read_bytes()
                     for path in folder.iterdir() if path.is_file()})
    return files


def main():
    parser = argparse.ArgumentParser(description="Package the verified loading-intro MOD collection with preserved musical data.")
    parser.add_argument("--resources", type=Path)
    args = parser.parse_args()
    files = copy_into(args.resources) if args.resources is not None else resources()
    print("Verified 11 loading-intro MODs with unchanged musical data and original credits ("
          + str(sum(map(len, files.values()))) + " bytes).")


if __name__ == "__main__":
    main()
