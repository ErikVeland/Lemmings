#!/usr/bin/env python3
"""List playlist reports or withdraw a reported playlist on the service host."""
import argparse
from contextlib import closing, contextmanager
import json
from pathlib import Path
import sqlite3

from playlists import PlaylistCatalogue, playlist_id


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", required=True, type=Path)
    parser.add_argument("--remove", type=playlist_id)
    args = parser.parse_args()
    if not (args.data / "rankings.sqlite3").is_file():
        parser.error("Choose an existing service database directory.")
    @contextmanager
    def database():
        with closing(sqlite3.connect(args.data / "rankings.sqlite3", timeout=10)) as db:
            db.row_factory = sqlite3.Row
            with db:
                yield db

    if args.remove:
        PlaylistCatalogue(database).moderate(args.remove)
        return
    with database() as db:
        for row in db.execute("""
            SELECT p.id, json_extract(p.content,'$.name') AS name, p.revision, count(*) AS reports
            FROM playlist_reports r JOIN community_playlists p
            ON p.id=r.playlist AND p.revision=r.revision
            WHERE p.content IS NOT NULL GROUP BY p.id
            ORDER BY reports DESC, p.id
        """):
            print(json.dumps(dict(row), ensure_ascii=False))


if __name__ == "__main__":
    main()
