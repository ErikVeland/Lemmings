#!/usr/bin/env python3
"""Build a deterministic metadata-only rotating pool from native verifier receipts.

This checks receipt structure and preservation of the baseline. It does not
replace the native qualification tool or the Swift manifest/rule validation.
"""
import argparse
import collections
import hashlib
import json
from pathlib import Path
import re

ENTRY_FIELDS = {
    "rank", "number", "title", "family", "source", "engine", "levelFingerprint",
    "rules", "rulesFingerprint", "provenSaved", "provenTicks", "finalStateHash",
}
RULE_FIELDS = {
    "allowedSkills", "maxTotal", "maxTypes", "maxPerLemming", "caps", "skillStockOverride",
    "direction", "fixedReleaseRate", "maxTicks", "minimumSaved", "noRewind",
    "maxTargetLemmings", "maxTurnsPerLemming", "terrainRule", "maximumSafeFallDistance",
    "rescueRequirementOverride",
}


def normalized(row):
    if set(row) != ENTRY_FIELDS or set(row["rules"]) - RULE_FIELDS:
        raise ValueError("Unexpected descriptor fields; no actions or external data allowed")
    if row["engine"] != "classic-dos-original" or not re.fullmatch(
        r"https://www\.lemmingsforums\.net/index\.php\?topic=\d+\.0", row["source"]
    ):
        raise ValueError("Unqualified engine or source")
    for key in ("levelFingerprint", "rulesFingerprint", "finalStateHash"):
        if not re.fullmatch(r"[0-9a-f]{64}", row[key]):
            raise ValueError(f"Malformed proof field {key}")
    # Swift Codable represents enum-key dictionaries as alternating key/value entries.
    row = json.loads(json.dumps(row))
    rules = row["rules"]
    for key in ("caps", "skillStockOverride"):
        if key in rules:
            values = rules[key]
            if not isinstance(values, list) or len(values) % 2:
                raise ValueError(f"Malformed {key}")
            pairs = list(zip(values[::2], values[1::2]))
            if len(set(k for k, _ in pairs)) != len(pairs):
                raise ValueError(f"Duplicate {key} keys")
            rules[key] = [element for pair in sorted(pairs) for element in pair]
    if "allowedSkills" in rules:
        rules["allowedSkills"] = sorted(rules["allowedSkills"])
    return row


def read_receipt(path):
    text = path.read_text()
    if text.count("CATALOGUE_BEGIN\n") != 1 or text.count("\nCATALOGUE_END") != 1:
        raise ValueError(f"Incomplete or ambiguous receipt {path}")
    rows = json.loads(text.split("CATALOGUE_BEGIN\n", 1)[1].split("\nCATALOGUE_END", 1)[0])
    count = re.findall(r"^CERTIFIED_COUNT (\d+)/(\d+)$", text, re.M)
    if len(count) != 1 or int(count[0][0]) != len(rows) or int(count[0][1]) < len(rows):
        raise ValueError(f"Receipt certification count mismatch {path}")
    return [normalized(row) for row in rows]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--v1", type=Path, required=True)
    parser.add_argument("--reverified", type=Path, required=True)
    parser.add_argument("--supplement", type=Path, nargs="+", required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--check", action="store_true", help="Compare exact bytes without writing")
    args = parser.parse_args()
    if args.v1.resolve() == args.output.resolve():
        raise ValueError("Never replace the original catalogue")
    old = [normalized(row) for row in json.loads(args.v1.read_text())]
    if old != read_receipt(args.reverified):
        raise ValueError("Original native evidence changed; fail closed")
    rows = old + [row for path in args.supplement for row in read_receipt(path)]
    keys = {(r["levelFingerprint"], r["rulesFingerprint"]) for r in rows}
    if len(keys) != len(rows) or not 0 < len(rows) <= 366:
        raise ValueError("Duplicate exact level/rule or out-of-window rotating pool")
    groups = collections.defaultdict(list)
    for row in rows:
        groups[row["family"]].append(row)
    ordered = [group[index] for index in range(max(map(len, groups.values())))
               for group in groups.values() if index < len(group)]
    output = (json.dumps(ordered, indent=2, ensure_ascii=False, sort_keys=True) + "\n").encode()
    if args.check:
        if args.output.read_bytes() != output:
            raise ValueError("Deterministic catalogue mismatch")
    else:
        # Explicit caller path only; leave v1 and receipt files untouched.
        args.output.write_bytes(output)
    print(f"{len(rows)} distinct entries across {len(groups)} families; SHA256 {hashlib.sha256(output).hexdigest()}")


if __name__ == "__main__":
    main()
