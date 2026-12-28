#!/usr/bin/env python3
"""Captylo sync: a small store of encrypted records that a user runs on their own server.

The apps encrypt everything before it leaves the device, so this file only ever sees an opaque id,
an opaque blob and its size. Python 3.10+, standard library only. See README.md next to it.

  GET  /v1/changes?after=<seq>  -> {"epoch", "items": [{"id", "seq", "data"}], "more"}
  POST /v1/changes              <- {"items": [{"id", "data"}]}  -> {"epoch"}

`data` is base64. A later record with the same id replaces the earlier one. `epoch` names this
database: when it changes, the apps send everything again.
"""

import base64
import binascii
import hashlib
import hmac
import json
import os
import re
import secrets
import sqlite3
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

MAX_BODY = 8 * 1024 * 1024
MAX_ITEMS = 500
MAX_STORED = 2 * 1024 * 1024 * 1024
PAGE_BYTES = 4 * 1024 * 1024
ITEM_ID = re.compile(r"[0-9a-f]{64}")


class Store:
    def __init__(self, path):
        self.lock = threading.Lock()
        self.db = sqlite3.connect(path, check_same_thread=False)
        # A replaced or removed record must not stay readable in free pages.
        self.db.execute("PRAGMA secure_delete = ON")
        with self.db:
            self.db.execute("CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)")
            self.db.execute(
                "CREATE TABLE IF NOT EXISTS items (seq INTEGER PRIMARY KEY AUTOINCREMENT, id TEXT NOT NULL UNIQUE, data BLOB NOT NULL)"
            )
            self.db.execute("INSERT OR IGNORE INTO meta VALUES ('epoch', ?)", (secrets.token_hex(16),))
        self.epoch = self.db.execute("SELECT value FROM meta WHERE key = 'epoch'").fetchone()[0]

    def put(self, items):
        """False when the store is full."""
        with self.lock:
            size = self.db.execute("SELECT COALESCE(SUM(LENGTH(data)), 0) FROM items").fetchone()[0]
            if size + sum(len(data) for _, data in items) > MAX_STORED:
                return False
            with self.db:
                # REPLACE gives the record a new seq, so every device sees it as a change.
                self.db.executemany("INSERT OR REPLACE INTO items (id, data) VALUES (?, ?)", items)
            return True

    def changes(self, after):
        items, size = [], 0
        with self.lock:
            rows = self.db.execute("SELECT seq, id, data FROM items WHERE seq > ? ORDER BY seq", (after,))
            for seq, item_id, data in rows:
                if items and (len(items) == MAX_ITEMS or size + len(data) > PAGE_BYTES):
                    return items, True
                items.append({"id": item_id, "seq": seq, "data": base64.b64encode(data).decode()})
                size += len(data)
        return items, False


def parse_items(body):
    """[(id, bytes)], or None when the body is not what the apps send."""
    try:
        items = json.loads(body)["items"]
        parsed = [(item["id"], base64.b64decode(item["data"], validate=True)) for item in items]
    except (ValueError, KeyError, TypeError, binascii.Error):
        return None
    if len(parsed) > MAX_ITEMS or not all(isinstance(i, str) and ITEM_ID.fullmatch(i) for i, _ in parsed):
        return None
    return parsed


def make_handler(store, token_hash):
    class Handler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"
        server_version = "captylo-sync"
        sys_version = ""
        timeout = 60

        def do_GET(self):
            url = urlsplit(self.path)
            if url.path == "/health":
                return self.reply(200, {"ok": True})
            if not self.allowed(url):
                return
            after = parse_qs(url.query).get("after", ["0"])[0]
            if not re.fullmatch(r"[0-9]{1,18}", after):
                return self.reply(400, {"error": "bad_request"})
            items, more = store.changes(int(after))
            self.reply(200, {"epoch": store.epoch, "items": items, "more": more})

        def do_POST(self):
            # An unread body would be taken for the next request of this connection.
            self.close_connection = True
            if not self.allowed(urlsplit(self.path)):
                return
            length = self.headers.get("Content-Length", "")
            if not re.fullmatch(r"[0-9]{1,12}", length):
                return self.reply(411, {"error": "length_required"})
            if int(length) > MAX_BODY:
                return self.reply(413, {"error": "too_large"})
            items = parse_items(self.rfile.read(int(length)))
            if items is None:
                return self.reply(400, {"error": "bad_request"})
            if not store.put(items):
                return self.reply(507, {"error": "full"})
            self.reply(200, {"epoch": store.epoch})

        def allowed(self, url):
            sent = self.headers.get("Authorization", "").removeprefix("Bearer ")
            if not hmac.compare_digest(hashlib.sha256(sent.encode()).hexdigest(), token_hash):
                self.reply(401, {"error": "unauthorized"})
                return False
            if url.path != "/v1/changes":
                self.reply(404, {"error": "not_found"})
                return False
            return True

        def reply(self, status, value):
            body = json.dumps(value).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            if self.close_connection:
                self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *_):
            """No request log."""

    return Handler


def main():
    token_hash = os.environ.get("CAPTYLO_SYNC_TOKEN_SHA256", "").strip().lower()
    if not ITEM_ID.fullmatch(token_hash):
        sys.exit("CAPTYLO_SYNC_TOKEN_SHA256 must be the SHA-256 of the access code, in hex")
    os.umask(0o077)
    store = Store(os.environ.get("CAPTYLO_SYNC_DB", "captylo-sync.sqlite"))
    port = int(os.environ.get("CAPTYLO_SYNC_PORT", "8787"))
    # Local only: HTTPS is the reverse proxy's job.
    ThreadingHTTPServer(("127.0.0.1", port), make_handler(store, token_hash)).serve_forever()


if __name__ == "__main__":
    main()
