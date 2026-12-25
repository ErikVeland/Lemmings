import http.client
import json
from datetime import datetime, timedelta, timezone
from pathlib import Path
import sqlite3
import tempfile
import threading
import unittest

from server import CountStore, TelemetryServer, validate_event


class TelemetryTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.store = CountStore(Path(self.temporary.name) / "counts.sqlite3")

    def tearDown(self):
        self.temporary.cleanup()

    def test_accepts_only_fixed_anonymous_fields(self):
        good = {"v": 1, "event": "level_start", "game": "lemmings",
                "level": "level-54", "mode": "hot_seat"}
        self.assertEqual(validate_event(good), ("level_start", "lemmings", "level-54", "hot_seat", 1))
        self.assertEqual(validate_event(dict(good, game="lemmings2", level="practice")),
                         ("level_start", "lemmings2", "practice", "hot_seat", 1))
        saved = dict(good, event="lemmings_saved", amount=23)
        self.assertEqual(validate_event(saved), ("lemmings_saved", "lemmings", "level-54", "hot_seat", 23))
        registration = {"v": 1, "event": "installation_opt_in", "game": None, "level": None, "mode": None}
        self.assertEqual(validate_event(registration), ("installation_opt_in", "", "", "", 1))
        for extra in [{"deviceID": "private"}, {"amount": 2}, {"game": "lemmings"}]:
            with self.assertRaises(ValueError):
                validate_event(dict(registration, **extra))
        for bad in [
            dict(good, playerID="someone"),
            dict(good, level="Private level name"),
            dict(good, game="fan", level="my-pack"),
            dict(good, mode="someone"),
            dict(good, event=[]),
            dict(good, game=[]),
            dict(good, v=True),
            dict(good, amount=3),
            dict(saved, amount=0),
            dict(saved, amount=True),
            dict(saved, amount=1_000_001),
            {key: value for key, value in saved.items() if key != "amount"},
        ]:
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                validate_event(bad)

    def test_country_v2_accepts_only_known_codes_on_rescues(self):
        event = {"v": 2, "event": "lemmings_saved", "amount": 100, "country": "AU"}
        self.assertEqual(validate_event(event), ("lemmings_saved", "", "", "", 100, "AU"))
        for bad in [dict(event, country="ZZ"), dict(event, country="au"), dict(event, country="001"),
                    dict(event, country=None), dict(event, country=[]), dict(event, v=1),
                    dict(event, event="level_start"), dict(event, playerID="private"), dict(event, ip="1.2.3.4"),
                    dict(event, game="lemmings"), dict(event, level="level-1"), dict(event, mode="solo"),
                    dict(event, amount=0), dict(event, amount=True)]:
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                validate_event(bad)

    def test_country_totals_match_worldwide_and_group_small_countries(self):
        legacy = ("lemmings_saved", "lemmings", "level-1", "solo", 27)
        self.store.add(legacy)
        for amount, country in [(120, "AU"), (100, "NO"), (100, "GB"), (99, "NZ")]:
            self.store.add(("lemmings_saved", "", "", "", amount, country))
        self.store.add(("level_win", "lemmings", "level-1", "solo", 1))
        result = self.store.saved_by_country()
        self.assertEqual(result["saved"], 446)
        self.assertEqual(self.store.saved_total(), 446)
        self.assertEqual(result["unattributed"], 27)
        self.assertEqual(result["smallCountryRescues"], 99)
        self.assertEqual(result["countries"], [{"country":"AU","saved":120}, {"country":"GB","saved":100}, {"country":"NO","saved":100}])
        with sqlite3.connect(self.store.path) as db:
            self.assertEqual([row[1] for row in db.execute("PRAGMA table_info(country_saved_totals)")], ["country", "count"])
            self.assertNotIn("country", [row[1] for row in db.execute("PRAGMA table_info(counts)")])

    def test_legacy_database_remains_unattributed_after_additive_migration(self):
        database = Path(self.temporary.name) / "old.sqlite3"
        with sqlite3.connect(database) as db:
            db.execute("CREATE TABLE lifetime_totals(name TEXT PRIMARY KEY, count INTEGER NOT NULL)")
            db.execute("INSERT INTO lifetime_totals VALUES ('lemmings_saved', 198115)")
        migrated = CountStore(database)
        self.assertEqual(migrated.saved_by_country(), {"saved":198115, "unattributed":198115,
            "smallCountryRescues":0, "minimumCountryRescues":100, "countries":[]})
        migrated.add(("lemmings_saved", "", "", "", 105, "AU"))
        self.assertEqual(migrated.saved_total(), 198220)
        self.assertEqual(migrated.saved_by_country()["unattributed"], 198115)

    def test_store_contains_aggregate_counts_only(self):
        event = ("level_win", "lemmings", "level-54", "solo", 1)
        self.store.add(event)
        self.store.add(event)
        rows = self.store.summary(7)["counts"]
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["count"], 2)
        with sqlite3.connect(self.store.path) as db:
            columns = [row[1] for row in db.execute("PRAGMA table_info(counts)")]
        self.assertEqual(columns, ["day", "event", "game", "level", "mode", "count"])
        self.assertEqual(self.store.path.stat().st_mode & 0o777, 0o600)

    def test_lifetime_saved_total_survives_daily_pruning(self):
        saved = ("lemmings_saved", "fan", "all", "hot_seat", 42)
        self.store.add(saved)
        self.store.add(saved)
        self.assertEqual(self.store.saved_total(), 84)
        self.assertEqual(self.store.summary(7)["counts"][0]["count"], 84)
        old_day = (datetime.now(timezone.utc).date() - timedelta(days=91)).isoformat()
        with sqlite3.connect(self.store.path) as db:
            db.execute("UPDATE counts SET day = ?", (old_day,))
        self.assertEqual(self.store.summary(7)["counts"], [])
        self.assertEqual(self.store.saved_total(), 84)

    def test_summary_groups_days_and_prunes_old_counts(self):
        today = datetime.now(timezone.utc).date()
        with sqlite3.connect(self.store.path) as db:
            for age, count in [(0, 1), (6, 2), (8, 3), (91, 4)]:
                db.execute("""INSERT INTO counts VALUES (?, ?, ?, ?, ?, ?)""",
                           ((today - timedelta(days=age)).isoformat(),
                            "level_fail", "lemmings", "level-3", "solo", count))
        self.assertEqual(self.store.summary(7)["counts"][0]["count"], 3)
        self.assertEqual(self.store.summary(30)["counts"][0]["count"], 6)
        with sqlite3.connect(self.store.path) as db:
            self.assertEqual(db.execute("SELECT COUNT(*) FROM counts").fetchone()[0], 3)

    def test_opted_in_install_total_is_lifetime_and_private(self):
        self.assertEqual(self.store.summary(7)["optedInInstalls"], 0)
        self.store.add(("installation_opt_in", "", "", "", 1))
        self.store.add(("installation_opt_in", "", "", "", 1))
        old_day = (datetime.now(timezone.utc).date() - timedelta(days=91)).isoformat()
        with sqlite3.connect(self.store.path) as db:
            db.execute("UPDATE counts SET day = ?", (old_day,))
        for days in [7, 30]:
            summary = self.store.summary(days)
            self.assertEqual(summary["optedInInstalls"], 2)
            self.assertEqual(summary["counts"], [])
        self.assertEqual(self.store.saved_total(), 0)

    def test_http_auth_and_validation(self):
        token = "a" * 32
        server = TelemetryServer(("127.0.0.1", 0), self.store, token)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            connection = http.client.HTTPConnection("127.0.0.1", server.server_port)
            payload = {"v": 1, "event": "level_fail", "game": "lemmings2",
                       "level": "t3-l4", "mode": "solo"}
            connection.request("POST", "/v1/event", json.dumps(payload),
                               {"Content-Type": "application/json"})
            self.assertEqual(connection.getresponse().status, 204)
            registration = {"v": 1, "event": "installation_opt_in", "game": None, "level": None, "mode": None}
            connection.request("POST", "/v1/event", json.dumps(registration),
                               {"Content-Type": "application/json"})
            self.assertEqual(connection.getresponse().status, 204)
            connection.request("GET", "/v1/dashboard?days=30")
            self.assertEqual(connection.getresponse().status, 401)
            connection.request("GET", "/v1/dashboard?days=30",
                               headers={"Authorization": "Bearer " + token})
            response = connection.getresponse()
            self.assertEqual(response.status, 200)
            summary = json.loads(response.read())
            self.assertEqual(summary["counts"][0]["count"], 1)
            self.assertEqual(summary["optedInInstalls"], 1)
            connection.request("GET", "/v1/saved")
            response = connection.getresponse()
            self.assertEqual(response.status, 200)
            self.assertEqual(json.loads(response.read()), {"saved": 0})
            connection.request("POST", "/v1/event", json.dumps(dict(payload, event="lemmings_saved", amount=7)),
                               {"Content-Type": "application/json"})
            self.assertEqual(connection.getresponse().status, 204)
            connection.request("GET", "/v1/saved")
            self.assertEqual(json.loads(connection.getresponse().read()), {"saved": 7})
            connection.request("POST", "/v1/event", json.dumps({"v":2,"event":"lemmings_saved","amount":105,"country":"AU"}),
                               {"Content-Type": "application/json"})
            self.assertEqual(connection.getresponse().status, 204)
            connection.request("GET", "/v1/saved-by-country")
            response = connection.getresponse()
            self.assertEqual(response.status, 200)
            self.assertEqual(json.loads(response.read()), {"saved":112,"unattributed":7,"smallCountryRescues":0,
                "minimumCountryRescues":100,"countries":[{"country":"AU","saved":105}]})
            connection.request("GET", "/v1/saved-by-country?country=AU")
            self.assertEqual(connection.getresponse().status, 400)
            connection.request("GET", "/v1/saved?days=30")
            self.assertEqual(connection.getresponse().status, 400)
            connection.request("GET", "/v1/contributors.md")
            response = connection.getresponse()
            self.assertEqual(response.status, 200)
            self.assertEqual(response.headers["Content-Type"], "text/markdown; charset=utf-8")
            self.assertIn(b"# Contributors", response.read())
            connection.request("GET", "/v1/contributors.md?private=1")
            self.assertEqual(connection.getresponse().status, 404)
            connection.request("POST", "/v1/event", json.dumps(dict(payload, profile="LEM")),
                               {"Content-Type": "application/json"})
            self.assertEqual(connection.getresponse().status, 400)
            connection.close()
        finally:
            server.shutdown()
            server.server_close()
            thread.join(timeout=2)


if __name__ == "__main__":
    unittest.main()
