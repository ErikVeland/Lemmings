"""Publish or withdraw the public Golden Path marker from the service host."""
import argparse
from contextlib import closing, contextmanager
from datetime import datetime
import json
from pathlib import Path
import re
import sqlite3
import uuid

SCHEMA = """
CREATE TABLE IF NOT EXISTS golden_path_markers (
    id TEXT PRIMARY KEY, published_at TEXT NOT NULL UNIQUE, payload TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS golden_path_head (
    singleton INTEGER PRIMARY KEY CHECK(singleton = 1), marker TEXT
);
"""


def validated_marker(marker):
    if not isinstance(marker, dict) or set(marker) != {"id", "publishedAt", "position"}:
        raise ValueError("The marker must contain only its ID, publication date and position.")
    identifier, published, position = marker["id"], marker["publishedAt"], marker["position"]
    if not isinstance(identifier, str) or str(uuid.UUID(identifier)) != identifier.lower():
        raise ValueError("The marker ID must be a UUID.")
    if not isinstance(published, str) or not re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z", published):
        raise ValueError("Use a UTC publication date with seconds.")
    datetime.strptime(published, "%Y-%m-%dT%H:%M:%SZ")
    required = {"manifestRevision", "rulesRevision", "slotCount", "consecutiveClears"}
    if not isinstance(position, dict) or set(position) not in (required, required | {"totalClears"}):
        raise ValueError("The position must contain only the approved route revisions and clear counts.")
    for field in ("manifestRevision", "rulesRevision"):
        if not isinstance(position[field], str) or not re.fullmatch(r"[A-Za-z0-9._-]{1,256}", position[field]):
            raise ValueError("The route revision is invalid.")
    slots, clears = position["slotCount"], position["consecutiveClears"]
    if type(slots) is not int or type(clears) is not int or not 0 <= clears <= slots <= 10_000 or slots == 0:
        raise ValueError("The route slot counts are invalid.")
    if "totalClears" in position:
        total = position["totalClears"]
        if type(total) is not int or not clears <= total <= slots:
            raise ValueError("Total clears must include consecutive clears without exceeding route length.")
    return dict(id=identifier.lower(), publishedAt=published, position=position)


class GoldenPathCatalogue:
    def __init__(self, database):
        self.database = database
        with database() as db:
            db.executescript(SCHEMA)

    def current(self):
        with self.database() as db:
            row = db.execute("""SELECT payload FROM golden_path_head
                                LEFT JOIN golden_path_markers ON id=marker
                                WHERE singleton=1""").fetchone()
        if row is None:
            return 404, None
        return (410, None) if row[0] is None else (200, json.loads(row[0]))

    def publish(self, marker, expected_id=None):
        marker = validated_marker(marker)
        payload = json.dumps(marker, sort_keys=True, separators=(",", ":"))
        with self.database() as db:
            db.execute("BEGIN IMMEDIATE")
            if expected_id is not None:
                current = db.execute("SELECT marker FROM golden_path_head WHERE singleton=1").fetchone()
                if current is None or current[0] != expected_id:
                    raise ValueError("The public marker changed; verify the current snapshot before publishing.")
            existing = db.execute("SELECT payload FROM golden_path_markers WHERE id=?", (marker["id"],)).fetchone()
            if existing:
                if existing[0] != payload:
                    raise ValueError("Publish a changed marker with a new ID.")
                return
            last = db.execute("SELECT max(published_at) FROM golden_path_markers").fetchone()[0]
            if last is not None and marker["publishedAt"] <= last:
                raise ValueError("Use a publication date later than the last marker.")
            db.execute("INSERT INTO golden_path_markers VALUES(?,?,?)",
                       (marker["id"], marker["publishedAt"], payload))
            db.execute("INSERT INTO golden_path_head VALUES(1,?) ON CONFLICT(singleton) DO UPDATE SET marker=excluded.marker",
                       (marker["id"],))

    def withdraw(self):
        with self.database() as db:
            db.execute("INSERT INTO golden_path_head VALUES(1,NULL) ON CONFLICT(singleton) DO UPDATE SET marker=NULL")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", required=True, type=Path)
    operation = parser.add_mutually_exclusive_group(required=True)
    operation.add_argument("--publish", type=Path)
    operation.add_argument("--withdraw", action="store_true")
    parser.add_argument("--expect-current", type=lambda value: str(uuid.UUID(value)),
                        help="Only publish if this marker is still the public head.")
    args = parser.parse_args()
    if args.expect_current and args.withdraw:
        parser.error("--expect-current requires --publish.")
    database_file = args.data / "rankings.sqlite3"
    if not database_file.is_file():
        parser.error("Choose an existing service database directory.")

    @contextmanager
    def database():
        with closing(sqlite3.connect(database_file, timeout=10)) as db, db:
            yield db

    catalogue = GoldenPathCatalogue(database)
    try:
        if args.publish:
            with args.publish.open("rb") as source:
                payload = source.read(8_193)
            if len(payload) > 8_192:
                raise ValueError("The marker file exceeds the size limit.")
            catalogue.publish(json.loads(payload), expected_id=args.expect_current)
        else:
            catalogue.withdraw()
    except (OSError, ValueError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
