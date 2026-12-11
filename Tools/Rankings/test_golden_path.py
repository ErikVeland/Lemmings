import json
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
import uuid

from server import Handler, Server, Store


class GoldenPathTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.store = Store(folder.name)
        server = Server(("127.0.0.1", 0), Handler)
        server.store = self.store
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        self.url = f"http://127.0.0.1:{server.server_port}/v1/golden-path/marker"
        self.marker = dict(id=str(uuid.uuid4()), publishedAt="2026-12-02T00:00:00Z",
                           position=dict(manifestRevision="learning-33", rulesRevision="classic-dos-v1",
                                         slotCount=295, consecutiveClears=79))

    def read(self, method="GET"):
        request = urllib.request.Request(self.url, method=method)
        try:
            with urllib.request.urlopen(request, timeout=3) as response:
                return response.status, json.loads(response.read())
        except urllib.error.HTTPError as error:
            with error:
                return error.code, None

    def test_public_read_and_operator_withdrawal(self):
        self.assertEqual(self.read(), (404, None))
        self.store.golden_path.publish(self.marker)
        self.assertEqual(self.read(), (200, self.marker))
        self.assertEqual(self.read("PUT"), (405, None))
        self.store.golden_path.withdraw()
        self.assertEqual(self.read(), (410, None))
        reopened = Store(self.store.root)
        self.assertEqual(reopened.golden_path.current(), (410, None))

    def test_private_fields_and_inconsistent_or_replayed_markers_are_rejected(self):
        self.store.golden_path.publish(self.marker)
        self.store.golden_path.publish(self.marker)
        changed = dict(self.marker, position=dict(self.marker["position"], consecutiveClears=80))
        for invalid in [dict(self.marker, roster=["private"]),
                        dict(self.marker, position=dict(self.marker["position"], consecutiveClears=296)),
                        changed, dict(self.marker, id=str(uuid.uuid4()), publishedAt="2026-12-01T00:00:00Z")]:
            with self.assertRaises(ValueError):
                self.store.golden_path.publish(invalid)
        self.assertEqual(self.read(), (200, self.marker))

    def test_total_and_consecutive_are_separate_for_existing_clients(self):
        self.store.golden_path.publish(self.marker)
        newer = dict(self.marker, id=str(uuid.uuid4()), publishedAt="2026-12-03T00:00:00Z",
                     position=dict(self.marker["position"], consecutiveClears=0, totalClears=74))
        with self.assertRaises(ValueError):
            self.store.golden_path.publish(newer, expected_id=str(uuid.uuid4()))
        self.assertEqual(self.read(), (200, self.marker))
        self.store.golden_path.publish(newer, expected_id=self.marker["id"])
        self.assertEqual(self.read(), (200, newer))
        for total in (False, 20, 296):
            invalid = dict(newer, position=dict(newer["position"], consecutiveClears=30, totalClears=total))
            with self.assertRaises(ValueError):
                self.store.golden_path.publish(invalid)
        self.assertEqual(self.read(), (200, newer))

    def test_operator_can_publish_and_withdraw_with_the_service_running(self):
        source = self.store.root / "marker.json"
        source.write_text(json.dumps(self.marker))
        command = [sys.executable, str(Path(__file__).with_name("golden_path.py")), "--data", str(self.store.root)]
        subprocess.run(command + ["--publish", str(source)], check=True, timeout=5)
        self.assertEqual(self.read(), (200, self.marker))
        subprocess.run(command + ["--withdraw"], check=True, timeout=5)
        self.assertEqual(self.read(), (410, None))
