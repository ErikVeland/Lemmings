import json
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
import uuid

from server import Handler, Server, Store


class PlaylistTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.store = Store(folder.name)
        server = Server(("127.0.0.1", 0), Handler)
        server.store = self.store
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        self.base = f"http://127.0.0.1:{server.server_port}"
        self.id = str(uuid.uuid4())
        self.route = "/v1/playlists/" + self.id
        self.entry = dict(identity=dict(engine="classic", packID="fan:builders", levelID="01"),
                          sourceRevision="revision", packName="Builders", levelName="Over <There>")
        self.payload = dict(name="Ten Builders <3", creator="EKV", entries=[self.entry], expectedRevision=0)

    def call(self, path, method="GET", value=None, token=None):
        headers = {"Content-Type": "application/json"}
        if token:
            headers["Authorization"] = f"Bearer {token}"
        request = urllib.request.Request(self.base + path, method=method, headers=headers,
                                         data=json.dumps(value).encode() if value is not None else None)
        try:
            with urllib.request.urlopen(request, timeout=3) as result:
                return result.status, result.read()
        except urllib.error.HTTPError as error:
            with error:
                return error.code, error.read()

    def test_publish_browse_update_and_withdraw(self):
        def publish(value, token="a" * 64):
            status, body = self.call(self.route, "PUT", value, token)
            return status, json.loads(body)
        status, original = publish(self.payload)
        self.assertEqual(status, 200)
        self.assertEqual(original["revision"], 1)
        self.assertEqual(publish(self.payload), (200, original))
        self.assertEqual(publish(dict(self.payload, name="Stale edit"))[0], 409)
        self.assertEqual(publish(dict(self.payload, expectedRevision=1), "b" * 64)[0], 403)
        status, edited = publish(dict(self.payload, expectedRevision=1, name="Bridge Builders"))
        self.assertEqual((status, edited["revision"]), (200, 2))
        self.assertEqual(json.loads(self.call("/v1/playlists?q=bridge")[1])["playlists"][0]["name"], "Bridge Builders")
        self.assertEqual(json.loads(self.call(self.route)[1]), edited)
        status, preview = self.call("/p/" + self.id)
        self.assertEqual(status, 200)
        self.assertIn(b"Over &lt;There&gt;", preview)
        self.assertNotIn(b"Over <There>", preview)
        self.assertIn(b"ultimatelemmix-playlists://playlist/", preview)
        self.assertEqual(self.call("/p/" + self.id, "HEAD"), (200, b""))
        self.assertEqual(self.call(self.route, "DELETE", {"expectedRevision": 2}, token="b" * 64)[0], 403)
        self.assertEqual(self.call(self.route, "DELETE", {"expectedRevision": 1}, token="a" * 64)[0], 409)
        status, body = self.call(self.route, "DELETE", {"expectedRevision": 2}, token="a" * 64)
        self.assertEqual((status, json.loads(body)["revision"]), (200, 3))
        self.assertEqual(self.call(self.route, "DELETE", {"expectedRevision": 2}, token="a" * 64)[0], 200)
        self.assertEqual(self.call(self.route)[0], 404)
        self.assertEqual(publish(self.payload, "b" * 64)[0], 403)
        self.assertEqual(publish(dict(self.payload, expectedRevision=2))[0], 409)
        self.assertEqual(publish(dict(self.payload, expectedRevision=3))[1]["revision"], 4)
        self.assertEqual(self.call("/v1/playlists/owned", "DELETE", token="a" * 64)[0], 204)
        self.assertEqual(self.call(self.route)[0], 404)

    def test_invalid_and_private_fields(self):
        for value in [dict(self.payload, entries=[]), dict(self.payload, entries=[self.entry] * 2),
                      dict(self.payload, profileID="private"), dict(self.payload, entries=[dict(self.entry, path="/private")]),
                      dict(self.payload, entries=[dict(self.entry, identity=dict(self.entry["identity"], packID="/Users/person/file"))])]:
            with self.subTest(value=value):
                self.assertEqual(self.call(self.route, "PUT", value, "a" * 64)[0], 400)
        self.assertEqual(self.call(self.route, "PUT", self.payload)[0], 401)
        self.assertEqual(self.call(self.route)[0], 404)

    def test_report_is_deduplicated(self):
        self.assertEqual(self.call(self.route, "PUT", self.payload, "a" * 64)[0], 200)
        for _ in range(2):
            self.assertEqual(self.call(self.route + "/report", "POST", token="b" * 64)[0], 204)
        with self.store.db() as db:
            self.assertEqual(db.execute("SELECT count(*) FROM playlist_reports").fetchone()[0], 1)
