"""Published level lists, stored separately from profiles, scores and saves."""
from contextlib import closing
from html import escape
import hashlib
import json
import re
import time
import unicodedata
import uuid

MAX_BODY = 192 * 1024
PAGE_SIZE = 20

SCHEMA = """
CREATE TABLE IF NOT EXISTS community_playlists (
    id TEXT PRIMARY KEY, owner TEXT NOT NULL, revision INTEGER NOT NULL,
    content TEXT, search TEXT NOT NULL, updated INTEGER NOT NULL,
    moderated INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS playlist_catalogue ON community_playlists(updated DESC, id) WHERE content IS NOT NULL;
CREATE INDEX IF NOT EXISTS playlist_owner ON community_playlists(owner);
CREATE TABLE IF NOT EXISTS retired_playlist_owners (owner TEXT PRIMARY KEY);
CREATE TABLE IF NOT EXISTS playlist_reports (
    playlist TEXT NOT NULL, reporter TEXT NOT NULL, revision INTEGER NOT NULL,
    reported INTEGER NOT NULL, PRIMARY KEY (playlist, reporter)
);
"""


def owner_key(token):
    if not re.fullmatch(r"[a-f0-9]{64}", token or ""):
        raise PermissionError()
    return hashlib.sha256(token.encode()).hexdigest()


def playlist_id(value):
    result = str(uuid.UUID(value))
    if result != value.lower():
        raise ValueError("Invalid playlist ID")
    return result


def text(value, limit):
    if not isinstance(value, str) or not 1 <= len(value.encode()) <= limit:
        raise ValueError("Invalid playlist text")
    if value != value.strip() or any(unicodedata.category(c) in {"Cc", "Cs"} for c in value):
        raise ValueError("Invalid playlist text")
    return value


def stable_reference(value):
    value = text(value, 256)
    if value.startswith(("/", "~", "\\")) or "://" in value or "\\" in value:
        raise ValueError("Invalid level reference")
    return value


def validate(payload):
    if set(payload) != {"name", "creator", "entries", "expectedRevision"}:
        raise ValueError("Invalid playlist fields")
    name = text(payload["name"], 128)
    creator = payload["creator"]
    if not isinstance(creator, str) or not re.fullmatch(r"[A-Z0-9]{1,3}", creator):
        raise ValueError("Invalid creator")
    revision = payload["expectedRevision"]
    if type(revision) is not int or not 0 <= revision < 2**31 - 1:
        raise ValueError("Invalid revision")
    entries = payload["entries"]
    if not isinstance(entries, list) or not 1 <= len(entries) <= 100:
        raise ValueError("Invalid level count")
    seen = set()
    for entry in entries:
        if not isinstance(entry, dict) or set(entry) != {"identity", "sourceRevision", "packName", "levelName"}:
            raise ValueError("Invalid level fields")
        identity = entry["identity"]
        if not isinstance(identity, dict) or set(identity) != {"engine", "packID", "levelID"}:
            raise ValueError("Invalid level identity")
        if identity["engine"] not in ("classic", "lemmings2", "lemmings3", "neolemmix"):
            raise ValueError("Invalid engine")
        key = identity["engine"], stable_reference(identity["packID"]), stable_reference(identity["levelID"])
        if key in seen:
            raise ValueError("Duplicate level")
        seen.add(key)
        stable_reference(entry["sourceRevision"])
        text(entry["packName"], 256)
        text(entry["levelName"], 256)
    return dict(name=name, creator=creator, entries=entries), revision


class PlaylistConflict(Exception):
    pass


class PlaylistForbidden(Exception):
    pass


class PlaylistCatalogue:
    def __init__(self, connect):
        self.connect = connect
        with closing(connect()) as db, db:
            db.executescript(SCHEMA)

    @staticmethod
    def envelope(row):
        return dict(id=row["id"], revision=row["revision"], **json.loads(row["content"]))

    def get(self, identifier):
        with closing(self.connect()) as db:
            row = db.execute("SELECT * FROM community_playlists WHERE id=? AND content IS NOT NULL",
                             (identifier,)).fetchone()
            return self.envelope(row) if row else None

    def browse(self, query, page):
        with closing(self.connect()) as db:
            rows = db.execute(
                """SELECT id,revision,json_extract(content,'$.name') AS name,
                          json_extract(content,'$.creator') AS creator,
                          json_array_length(content,'$.entries') AS levelCount
                   FROM community_playlists WHERE content IS NOT NULL AND instr(search,?)>0
                   ORDER BY updated DESC,id LIMIT ? OFFSET ?""",
                (query.casefold(), PAGE_SIZE + 1, page * PAGE_SIZE)).fetchall()
            return dict(playlists=[dict(row) for row in rows[:PAGE_SIZE]], hasMore=len(rows) > PAGE_SIZE)

    def publish(self, identifier, token, payload):
        owner = owner_key(token)
        value, expected = validate(payload)
        content = json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
        search = (value["name"] + " " + value["creator"]).casefold()
        with closing(self.connect()) as db, db:
            db.execute("BEGIN IMMEDIATE")
            if db.execute("SELECT 1 FROM retired_playlist_owners WHERE owner=?", (owner,)).fetchone():
                raise PlaylistForbidden()
            old = db.execute("SELECT * FROM community_playlists WHERE id=?", (identifier,)).fetchone()
            if old:
                if old["owner"] != owner or old["moderated"]:
                    raise PlaylistForbidden()
                if old["content"] == content:
                    return self.envelope(old)
                if expected != old["revision"]:
                    raise PlaylistConflict()
            else:
                if expected != 0:
                    raise PlaylistConflict()
                total = db.execute("SELECT count(*) FROM community_playlists").fetchone()[0]
                mine = db.execute("SELECT count(*) FROM community_playlists WHERE owner=?", (owner,)).fetchone()[0]
                if total >= 2000 or mine >= 50:
                    raise OverflowError()
            revision = old["revision"] + 1 if old else 1
            db.execute("""INSERT INTO community_playlists(id,owner,revision,content,search,updated)
                          VALUES(?,?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET
                          revision=excluded.revision,content=excluded.content,search=excluded.search,updated=excluded.updated""",
                       (identifier, owner, revision, content, search, time.time_ns()))
            return dict(id=identifier, revision=revision, **value)

    def withdraw(self, identifier, token, expected):
        owner = owner_key(token)
        with closing(self.connect()) as db, db:
            db.execute("BEGIN IMMEDIATE")
            row = db.execute("SELECT * FROM community_playlists WHERE id=?", (identifier,)).fetchone()
            if not row:
                return 0
            if row["owner"] != owner or row["moderated"]:
                raise PlaylistForbidden()
            if row["content"] is None and expected in (row["revision"], row["revision"] - 1):
                return row["revision"]
            if expected != row["revision"]:
                raise PlaylistConflict()
            revision = expected + 1
            db.execute("UPDATE community_playlists SET content=NULL,search='',revision=? WHERE id=?", (revision, identifier))
            db.execute("DELETE FROM playlist_reports WHERE playlist=?", (identifier,))
            return revision

    def remove_owner(self, token):
        with closing(self.connect()) as db, db:
            db.execute("BEGIN IMMEDIATE")
            owner = owner_key(token)
            # Retain a marker only for credentials that have published.
            db.execute("""INSERT OR IGNORE INTO retired_playlist_owners
                          SELECT owner FROM community_playlists WHERE owner=? LIMIT 1""", (owner,))
            db.execute("""DELETE FROM playlist_reports WHERE reporter=? OR playlist IN
                          (SELECT id FROM community_playlists WHERE owner=?)""", (owner, owner))
            db.execute("""UPDATE community_playlists SET content=NULL, search='', moderated=1
                          WHERE owner=?""", (owner,))

    def report(self, identifier, token):
        reporter = owner_key(token)
        with closing(self.connect()) as db, db:
            db.execute("BEGIN IMMEDIATE")
            row = db.execute("SELECT revision FROM community_playlists WHERE id=? AND content IS NOT NULL",
                             (identifier,)).fetchone()
            if not row:
                return False
            count = db.execute("SELECT count(*) FROM playlist_reports WHERE playlist=?", (identifier,)).fetchone()[0]
            if count >= 50:
                return True
            db.execute("""INSERT INTO playlist_reports VALUES(?,?,?,?)
                          ON CONFLICT(playlist,reporter) DO UPDATE SET revision=excluded.revision,reported=excluded.reported
                          WHERE playlist_reports.revision != excluded.revision""",
                       (identifier, reporter, row["revision"], int(time.time())))
            return True

    def moderate(self, identifier):
        with closing(self.connect()) as db, db:
            db.execute("UPDATE community_playlists SET content=NULL,search='',moderated=1 WHERE id=?", (identifier,))

    def preview(self, identifier):
        item = self.get(identifier)
        if not item:
            return None
        title = escape(item["name"])
        items = "".join(f'<li>{escape(entry["levelName"])} · {escape(entry["packName"])}</li>'
                        for entry in item["entries"])
        return f"""<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{title}</title><meta property="og:title" content="{title}">
<meta property="og:description" content="By {escape(item["creator"])} · {len(item["entries"])} levels">
<h1>{title}</h1><p>By {escape(item["creator"])}</p>
<p>Open Community Playlists in Lemmings. Choose Open link and paste this page address or the playlist code.</p>
<p><a href="ultimatelemmings-playlists://playlist/{identifier}">Open in Ultimate Lemmings</a>
 · <a href="ultimatelemmix-playlists://playlist/{identifier}">Open in Ultimate Lemmix</a></p>
<p><code>{identifier}</code></p><ol>{items}</ol></html>""".encode()
