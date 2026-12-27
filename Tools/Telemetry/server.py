#!/usr/bin/env python3
"""Aggregate identifier-free game counts behind an HTTPS reverse proxy."""

from __future__ import annotations

import argparse
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
from hmac import compare_digest
from hashlib import sha256
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import sqlite3
import sys
from urllib.parse import parse_qs, urlsplit


LEVEL_EVENTS = {"level_start", "level_win", "level_fail", "level_abandon"}
SAVED_EVENT = "lemmings_saved"
INSTALLATION_EVENT = "installation_opt_in"
SIMPLE_EVENTS = {"active_day", INSTALLATION_EVENT, "all_soundtracks_selected", "all_soundtracks_downloaded"}
CLASSIC_GAMES = {
    "lemmings": 120,
    "ohNoMoreLemmings": 100,
    "xmasLemmings1991": 4,
    "xmasLemmings1992": 4,
    "holidayLemmings1993": 32,
    "holidayLemmings1994": 32,
    "ohYesMoreLemmings": 60,
}
L2_LEVEL = re.compile(r"t([1-9]|1[0-2])-l([1-9]|10)\Z")
L3_LEVEL = re.compile(r"level-([1-9][0-9]?)\Z")
MAX_BODY = 512
RETENTION_DAYS = 90
# ISO 3166-1 alpha-2 list from the public-domain IANA tz country table.
COUNTRY_CODES = frozenset("AD AE AF AG AI AL AM AO AQ AR AS AT AU AW AX AZ BA BB BD BE BF BG BH BI BJ BL BM BN BO BQ BR BS BT BV BW BY BZ CA CC CD CF CG CH CI CK CL CM CN CO CR CU CV CW CX CY CZ DE DJ DK DM DO DZ EC EE EG EH ER ES ET FI FJ FK FM FO FR GA GB GD GE GF GG GH GI GL GM GN GP GQ GR GS GT GU GW GY HK HM HN HR HT HU ID IE IL IM IN IO IQ IR IS IT JE JM JO JP KE KG KH KI KM KN KP KR KW KY KZ LA LB LC LI LK LR LS LT LU LV LY MA MC MD ME MF MG MH MK ML MM MN MO MP MQ MR MS MT MU MV MW MX MY MZ NA NC NE NF NG NI NL NO NP NR NU NZ OM PA PE PF PG PH PK PL PM PN PR PS PT PW PY QA RE RO RS RU RW SA SB SC SD SE SG SH SI SJ SK SL SM SN SO SR SS ST SV SX SY SZ TC TD TF TG TH TJ TK TL TM TN TO TR TT TV TW TZ UA UG UM US UY UZ VA VC VE VG VI VN VU WF WS YE YT ZA ZM ZW".split())
MIN_PUBLIC_COUNTRY_RESCUES = 100
# Only voluntary new team choices use the updated list. Legacy records and
# version-2 submissions remain compatible and no totals are removed.
RESCUE_COUNTRY_CODES = COUNTRY_CODES - {"IL"}
RESCUE_NONCE = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\Z")
# Keep receipts indefinitely; stop accepting new receipts before the existing
# 64 MiB DB ceiling, reserving ample headroom for legacy aggregates. Duplicate
# acknowledgements continue when capacity is reached.
RESCUE_MAX_DATABASE_BYTES = 40 * 1024 * 1024


class NonceConflict(ValueError):
    pass


class ReceiptCapacity(RuntimeError):
    pass


def validate_rescue(value: object) -> tuple[int, str | None, bytes, bytes]:
    if not isinstance(value, dict) or set(value) not in (
        {"event", "amount", "nonce"}, {"event", "amount", "country", "nonce"}
    ):
        raise ValueError("Invalid rescue fields")
    amount, country, nonce = value["amount"], value.get("country"), value["nonce"]
    if (value["event"] != SAVED_EVENT or type(amount) is not int or not 1 <= amount <= 1_000_000
        or (country is not None and (not isinstance(country, str) or country not in RESCUE_COUNTRY_CODES))
        or not isinstance(nonce, str) or not RESCUE_NONCE.fullmatch(nonce)):
        raise ValueError("Invalid rescue event")
    # Neither raw nonce nor amount/country are kept per event. Bind payload
    # fingerprint to independently random nonce so it cannot be reverse
    # enumerated from the database without knowing the nonce.
    nonce_bytes = nonce.encode("ascii")
    key = sha256(b"LemmingsRescueNonce.v3\0" + nonce_bytes).digest()
    payload = sha256(b"LemmingsRescuePayload.v3\0" + nonce_bytes + b"\0" +
                     str(amount).encode("ascii") + b"\0" + (country or "").encode("ascii")).digest()
    return amount, country, key, payload


def unique_json_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("Duplicate JSON key")
        result[key] = value
    return result


def validate_event(value: object) -> tuple[str, str, str, str, int] | tuple[str, str, str, str, int, str]:
    """Accept only fixed counts. Never store names, paths or supplied dates."""
    if not isinstance(value, dict):
        raise ValueError("Invalid event fields")
    # Country tagging is an explicit v2 saved event. Other events and every
    # existing client retain the exact v1 schema. No supplied identity, network
    # address, timestamp or arbitrary string is accepted.
    if type(value.get("v")) is int and value["v"] == 2:
        if set(value) != {"v", "event", "amount", "country"}:
            raise ValueError("Invalid country event fields")
        country, amount = value["country"], value["amount"]
        if (value["event"] != SAVED_EVENT or not isinstance(country, str) or country not in COUNTRY_CODES
                or type(amount) is not int or not 1 <= amount <= 1_000_000):
            raise ValueError("Invalid country event")
        # Country-tagged rescue events omit game, level and mode even in transit.
        # Daily rescue totals remain additive, but their detail is unattributed.
        return SAVED_EVENT, "", "", "", amount, country
    fields = {"v", "event", "game", "level", "mode"}
    if set(value) != (fields | {"amount"} if value.get("event") == SAVED_EVENT else fields):
        raise ValueError("Invalid event fields")
    if type(value["v"]) is not int or value["v"] != 1:
        raise ValueError("Unsupported event version")
    event, game, level, mode = (value[key] for key in ("event", "game", "level", "mode"))
    if not isinstance(event, str) or (game is not None and not isinstance(game, str)):
        raise ValueError("Invalid event kind or game")
    if level is not None and not isinstance(level, str):
        raise ValueError("Invalid level")
    if mode is not None and not isinstance(mode, str):
        raise ValueError("Invalid mode")
    if event in SIMPLE_EVENTS and game is None and level is None and mode is None:
        return event, "", "", "", 1
    if event not in LEVEL_EVENTS | {SAVED_EVENT} or mode not in {"solo", "hot_seat"}:
        raise ValueError("Invalid event kind or mode")
    amount = value.get("amount", 1)
    if type(amount) is not int or not 1 <= amount <= 1_000_000:
        raise ValueError("Invalid saved amount")
    if game == "fan" and level == "all":
        return event, game, level, mode, amount
    if game == "lemmings2" and isinstance(level, str) and (level == "practice" or L2_LEVEL.fullmatch(level)):
        return event, game, level, mode, amount
    if game == "lemmings3" and isinstance(level, str):
        match = L3_LEVEL.fullmatch(level)
        if match and int(match.group(1)) <= 90:
            return event, game, level, mode, amount
    if game in CLASSIC_GAMES and isinstance(level, str) and level.startswith("level-"):
        number = level[6:]
        if number.isascii() and number.isdecimal() and str(int(number)) == number:
            if 1 <= int(number) <= CLASSIC_GAMES[game]:
                return event, game, level, mode, amount
    raise ValueError("Invalid game or level")


class CountStore:
    """Store daily aggregates and lifetime totals, without identifiers."""

    def __init__(self, path: Path):
        self.path = path
        self.path.parent.mkdir(parents=True, exist_ok=True)
        with self.connect() as db:
            db.execute("""
                CREATE TABLE IF NOT EXISTS counts (
                    day TEXT NOT NULL,
                    event TEXT NOT NULL,
                    game TEXT NOT NULL,
                    level TEXT NOT NULL,
                    mode TEXT NOT NULL,
                    count INTEGER NOT NULL CHECK (count > 0),
                    PRIMARY KEY (day, event, game, level, mode)
                )
            """)
            db.execute("""
                CREATE TABLE IF NOT EXISTS lifetime_totals (
                    name TEXT PRIMARY KEY,
                    count INTEGER NOT NULL CHECK (count >= 0)
                )
            """)
            db.execute("""
                CREATE TABLE IF NOT EXISTS country_saved_totals (
                    country TEXT PRIMARY KEY CHECK (length(country) = 2),
                    count INTEGER NOT NULL CHECK (count > 0)
                )
            """)
            db.execute("""
                CREATE TABLE IF NOT EXISTS rescue_nonce_receipts (
                    nonce_hash BLOB PRIMARY KEY CHECK (length(nonce_hash)=32),
                    payload_hash BLOB NOT NULL CHECK (length(payload_hash)=32)
                ) WITHOUT ROWID
            """)
        self.path.chmod(0o600)

    @contextmanager
    def connect(self):
        db = sqlite3.connect(self.path, timeout=5)
        try:
            db.execute("PRAGMA busy_timeout=5000")
            db.execute("PRAGMA max_page_count=16384")  # At most 64 MiB at the default 4 KiB page size.
            with db:
                yield db
        finally:
            db.close()

    def add(self, event: tuple[str, str, str, str, int] | tuple[str, str, str, str, int, str]) -> None:
        today = datetime.now(timezone.utc).date()
        cutoff = (today - timedelta(days=RETENTION_DAYS - 1)).isoformat()
        kind, game, level, mode, amount, *country_fields = event
        country = country_fields[0] if country_fields else None
        if country is not None and (kind != SAVED_EVENT or country not in COUNTRY_CODES):
            raise ValueError("Invalid country aggregate")
        with self.connect() as db:
            self._add_in_transaction(db, today.isoformat(), cutoff, kind, game, level, mode, amount, country)

    @staticmethod
    def _add_in_transaction(db, day, cutoff, kind, game, level, mode, amount, country):
        db.execute("DELETE FROM counts WHERE day < ?", (cutoff,))
        db.execute("""
            INSERT INTO counts (day, event, game, level, mode, count)
            VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT (day, event, game, level, mode)
            DO UPDATE SET count = count + excluded.count
        """, (day, kind, game, level, mode, amount))
        if kind in {SAVED_EVENT, INSTALLATION_EVENT}:
            db.execute("""
                INSERT INTO lifetime_totals (name, count) VALUES (?, ?)
                ON CONFLICT (name) DO UPDATE SET count = count + excluded.count
            """, (kind, amount))
        # Never store country with daily, game, level, mode or individual
        # identifiers. The country and global count commit atomically.
        if country is not None:
            db.execute("""
                INSERT INTO country_saved_totals(country, count) VALUES (?, ?)
                ON CONFLICT(country) DO UPDATE SET count = count + excluded.count
            """, (country, amount))

    def add_rescue(self, rescue: tuple[int, str | None, bytes, bytes]) -> str:
        amount, country, key, payload = rescue
        today = datetime.now(timezone.utc).date()
        cutoff = (today - timedelta(days=RETENTION_DAYS - 1)).isoformat()
        with self.connect() as db:
            # Serializes competing submissions, atomically commits receipt and
            # counts, rolls back both if storage or aggregate write fails.
            db.execute("BEGIN IMMEDIATE")
            existing = db.execute("SELECT payload_hash FROM rescue_nonce_receipts WHERE nonce_hash = ?", (key,)).fetchone()
            if existing is not None:
                if not compare_digest(existing[0], payload):
                    raise NonceConflict("Nonce reused with another event")
                return "unchanged"
            page_count = db.execute("PRAGMA page_count").fetchone()[0]
            page_size = db.execute("PRAGMA page_size").fetchone()[0]
            if page_count * page_size >= RESCUE_MAX_DATABASE_BYTES:
                raise ReceiptCapacity("Receipt capacity reached")
            db.execute("INSERT INTO rescue_nonce_receipts (nonce_hash, payload_hash) VALUES (?, ?)", (key, payload))
            self._add_in_transaction(db, today.isoformat(), cutoff, SAVED_EVENT, "", "", "", amount, country)
            return "accepted"

    def saved_by_country(self) -> dict[str, object]:
        with self.connect() as db:
            db.execute("BEGIN")
            total = db.execute("SELECT count FROM lifetime_totals WHERE name = ?", (SAVED_EVENT,)).fetchone()
            rows = db.execute("SELECT country, count FROM country_saved_totals ORDER BY count DESC, country ASC").fetchall()
        saved = total[0] if total else 0
        attributed = sum(count for _, count in rows)
        if attributed > saved:
            raise ValueError("Country total exceeds worldwide total")
        public = [{"country": country, "saved": count} for country, count in rows if country in RESCUE_COUNTRY_CODES and count >= MIN_PUBLIC_COUNTRY_RESCUES]
        return {
            "saved": saved, "unattributed": saved - attributed,
            "smallCountryRescues": attributed - sum(row["saved"] for row in public),
            "minimumCountryRescues": MIN_PUBLIC_COUNTRY_RESCUES, "countries": public,
        }

    def saved_total(self) -> int:
        with self.connect() as db:
            row = db.execute("SELECT count FROM lifetime_totals WHERE name = ?", (SAVED_EVENT,)).fetchone()
        return row[0] if row else 0

    def summary(self, days: int) -> dict[str, object]:
        today = datetime.now(timezone.utc).date()
        cutoff = (today - timedelta(days=days - 1)).isoformat()
        retention_cutoff = (today - timedelta(days=RETENTION_DAYS - 1)).isoformat()
        with self.connect() as db:
            db.execute("DELETE FROM counts WHERE day < ?", (retention_cutoff,))
            rows = db.execute("""
                SELECT CASE WHEN event = 'active_day' THEN day ELSE '' END AS shown_day,
                    event, game, level, mode, SUM(count)
                FROM counts WHERE day >= ?
                GROUP BY shown_day, event, game, level, mode
                ORDER BY shown_day, event, game, level, mode
            """, (cutoff,)).fetchall()
            installs = db.execute("SELECT count FROM lifetime_totals WHERE name = ?",
                                  (INSTALLATION_EVENT,)).fetchone()
        return {
            "days": days,
            "optedInInstalls": installs[0] if installs else 0,
            "counts": [
                {"day": day or None, "event": event, "game": game or None,
                 "level": level or None, "mode": mode or None, "count": count}
                for day, event, game, level, mode, count in rows
            ],
        }


class TelemetryServer(ThreadingHTTPServer):
    def __init__(self, address: tuple[str, int], store: CountStore, admin_token: str):
        super().__init__(address, TelemetryHandler)
        self.store = store
        self.admin_token = admin_token

    def handle_error(self, request: object, client_address: object) -> None:
        # socketserver's default traceback includes the source network address.
        print("Telemetry request failed", file=sys.stderr)


class TelemetryHandler(BaseHTTPRequestHandler):
    server: TelemetryServer

    def log_message(self, format: str, *args: object) -> None:
        # BaseHTTPRequestHandler logs client addresses by default.
        pass

    def respond(self, status: int, value: dict[str, object] | None = None) -> None:
        body = b"" if value is None else json.dumps(value, separators=(",", ":")).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        if body:
            self.wfile.write(body)

    def do_POST(self) -> None:
        if self.path not in {"/v1/event", "/v3/rescue-events"}:
            self.respond(404)
            return
        if (self.headers.get("Origin") or self.headers.get("Transfer-Encoding")
                or len(self.headers.get_all("Content-Length", [])) != 1):
            self.respond(400)
            return
        if self.headers.get_content_type() != "application/json":
            self.respond(415)
            return
        try:
            length = int(self.headers.get("Content-Length", ""))
            if not 1 <= length <= MAX_BODY:
                raise ValueError("Invalid body size")
            raw = self.rfile.read(length)
            if len(raw) != length:
                raise ValueError("Incomplete body")
            if self.path == "/v3/rescue-events":
                rescue = validate_rescue(json.loads(raw, object_pairs_hook=unique_json_object))
            else:
                event = validate_event(json.loads(raw))
        except (ValueError, UnicodeDecodeError, json.JSONDecodeError):
            self.respond(400)
            return
        if self.path == "/v3/rescue-events":
            try:
                outcome = self.server.store.add_rescue(rescue)
            except NonceConflict:
                self.respond(409, {"error": "nonce_conflict"})
            except (ReceiptCapacity, sqlite3.Error):
                self.respond(503)
            else:
                self.respond(200, {"outcome": outcome})
            return
        try:
            self.server.store.add(event)
        except sqlite3.Error:
            self.respond(503)
            return
        self.respond(204)

    def do_GET(self) -> None:
        parsed = urlsplit(self.path)
        if self.path == "/v3/capabilities":
            self.respond(200, {"rescueEvents": 1})
            return
        if parsed.path == "/v1/contributors.md" and not parsed.query and not parsed.fragment:
            try:
                body = Path(__file__).with_name("contributors.md").read_bytes()
                if not 0 < len(body) <= 65_536:
                    raise ValueError("Invalid contributor list size")
                body.decode("utf-8")
            except (OSError, ValueError, UnicodeError):
                self.respond(503)
                return
            self.send_response(200)
            self.send_header("Content-Type", "text/markdown; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.send_header("X-Content-Type-Options", "nosniff")
            self.end_headers()
            self.wfile.write(body)
            return
        if parsed.path == "/v1/saved-by-country":
            if parsed.query or parsed.fragment:
                self.respond(400)
            else:
                try:
                    self.respond(200, self.server.store.saved_by_country())
                except (ValueError, sqlite3.Error):
                    self.respond(503)
            return
        if parsed.path == "/v1/saved":
            if parsed.query or parsed.fragment:
                self.respond(400)
            else:
                self.respond(200, {"saved": self.server.store.saved_total()})
            return
        if parsed.path != "/v1/dashboard":
            self.respond(404)
            return
        expected = "Bearer " + self.server.admin_token
        if not compare_digest(self.headers.get("Authorization", ""), expected):
            self.respond(401)
            return
        try:
            query = parse_qs(parsed.query, strict_parsing=True)
        except ValueError:
            self.respond(400)
            return
        if set(query) != {"days"} or query["days"] not in [["7"], ["30"]]:
            self.respond(400)
            return
        self.respond(200, self.server.store.summary(int(query["days"][0])))


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db", required=True, type=Path, help="Absolute SQLite database path")
    parser.add_argument("--port", type=int, default=8765)
    args = parser.parse_args()
    token = os.environ.get("LEMMINGS_TELEMETRY_ADMIN_TOKEN", "")
    if not args.db.is_absolute() or len(token) < 32 or not 1 <= args.port <= 65535:
        parser.error("Use an absolute --db, a 32-character admin token and a valid --port")
    server = TelemetryServer(("127.0.0.1", args.port), CountStore(args.db), token)
    server.serve_forever()


if __name__ == "__main__":
    main()
