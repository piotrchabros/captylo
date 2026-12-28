import base64
import hashlib
import json
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer
from pathlib import Path

import sync_server

TOKEN = "test-code"
A, B = "a" * 64, "b" * 64


class SyncServerTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)
        self.path = str(Path(self.folder.name) / "sync.sqlite")
        self.store = sync_server.Store(self.path)
        self.addCleanup(self.store.db.close)
        handler = sync_server.make_handler(self.store, hashlib.sha256(TOKEN.encode()).hexdigest())
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), handler)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)

    def call(self, path, body=None, token=TOKEN):
        data = body if body is None or isinstance(body, bytes) else json.dumps(body).encode()
        request = urllib.request.Request(
            f"http://127.0.0.1:{self.server.server_port}{path}", data=data, headers={"Authorization": f"Bearer {token}"}
        )
        try:
            with urllib.request.urlopen(request) as answer:
                return answer.status, json.load(answer)
        except urllib.error.HTTPError as error:
            with error:
                return error.code, json.load(error)

    def put(self, *items):
        return self.call("/v1/changes", {"items": [{"id": i, "data": base64.b64encode(d).decode()} for i, d in items]})[0]

    def test_needs_the_access_code(self):
        self.assertEqual(self.call("/v1/changes", token="other")[0], 401)
        self.assertEqual(self.call("/v1/changes", {"items": []}, token="")[0], 401)
        self.assertEqual(self.call("/health", token="")[0], 200)
        self.assertEqual(self.call("/v1/other")[0], 404)

    def test_a_replaced_record_comes_again_and_its_old_data_is_gone(self):
        self.assertEqual(self.put((A, b"first-secret"), (B, b"second")), 200)
        _, page = self.call("/v1/changes?after=0")
        self.assertEqual([item["id"] for item in page["items"]], [A, B])
        last = page["items"][-1]["seq"]
        self.assertEqual(self.put((A, b"new")), 200)
        _, page = self.call(f"/v1/changes?after={last}")
        self.assertEqual([(i["id"], base64.b64decode(i["data"])) for i in page["items"]], [(A, b"new")])
        self.assertFalse(page["more"])
        self.assertNotIn(b"first-secret", Path(self.path).read_bytes())

    def test_pages(self):
        for start in range(0, 600, 300):
            self.assertEqual(self.put(*((f"{n:064x}", b"x") for n in range(start, start + 300))), 200)
        _, first = self.call("/v1/changes?after=0")
        self.assertTrue(first["more"])
        _, second = self.call(f"/v1/changes?after={first['items'][-1]['seq']}")
        self.assertFalse(second["more"])
        self.assertEqual(len(first["items"]) + len(second["items"]), 600)

    def test_refuses_what_the_apps_never_send(self):
        for body in (b"nonsense", {"items": [{"id": "../x", "data": ""}]}, {"items": [{"id": A, "data": "%"}]}, {"items": 5}, []):
            self.assertEqual(self.call("/v1/changes", body)[0], 400)
        self.assertEqual(self.call("/v1/changes?after=-1")[0], 400)

    def test_a_reopened_store_keeps_its_epoch(self):
        again = sync_server.Store(self.path)
        self.assertEqual(again.epoch, self.store.epoch)
        again.db.close()


if __name__ == "__main__":
    unittest.main()
