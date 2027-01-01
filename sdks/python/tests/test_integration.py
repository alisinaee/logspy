"""Runs the client against a tiny in-process LOGSPY server (HTTP + WebSocket)."""

import base64
import hashlib
import json
import socket
import struct
import threading
import time

import pytest

from logspy import LogSpyClient, LogSpyConfig
from logspy import network
from logspy.ws import WebSocket

GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"


def read_frame(conn, buf):
    while True:
        if len(buf) >= 2:
            n = buf[1] & 0x7F
            off = 2
            if n == 126 and len(buf) >= 4:
                n = struct.unpack("!H", bytes(buf[2:4]))[0]
                off = 4
            elif n == 126:
                n = None
            elif n == 127 and len(buf) >= 10:
                n = struct.unpack("!Q", bytes(buf[2:10]))[0]
                off = 10
            elif n == 127:
                n = None
            if n is not None:
                masked = buf[1] & 0x80
                total = off + (4 if masked else 0) + n
                if len(buf) >= total:
                    payload = bytes(buf[off + (4 if masked else 0): total])
                    if masked:
                        m = bytes(buf[off:off + 4])
                        payload = bytes(b ^ m[i % 4] for i, b in enumerate(payload))
                    op = buf[0] & 0x0F
                    del buf[:total]
                    return op, payload
        chunk = conn.recv(65536)
        if not chunk:
            return None
        buf += chunk


def frame(text):
    data = text.encode()
    return bytes([0x81, len(data)]) + data if len(data) < 126 else bytes([0x81, 126]) + struct.pack("!H", len(data)) + data


class FakeServer:
    def __init__(self):
        self.sock = socket.socket()
        self.sock.bind(("127.0.0.1", 0))
        self.sock.listen(5)
        self.port = self.sock.getsockname()[1]
        self.received = []
        self.requests = []
        self.conn_count = 0
        self.script = None
        self.conns = []
        threading.Thread(target=self._accept, daemon=True).start()

    def _accept(self):
        while True:
            try:
                conn, _ = self.sock.accept()
            except OSError:
                return
            threading.Thread(target=self._handle, args=(conn,), daemon=True).start()

    def _handle(self, conn):
        data = b""
        while b"\r\n\r\n" not in data:
            chunk = conn.recv(4096)
            if not chunk:
                return
            data += chunk
        head, _, rest = data.partition(b"\r\n\r\n")
        lines = head.decode().split("\r\n")
        method, path, _ = lines[0].split(" ")
        headers = {l.split(":", 1)[0].lower(): l.split(":", 1)[1].strip() for l in lines[1:]}
        self.requests.append((method, path, headers))
        if path.startswith("/api/v1/room/create"):
            length = int(headers.get("content-length", "0"))
            body = rest
            while len(body) < length:
                body += conn.recv(4096)
            self.create_body = json.loads(body)
            out = json.dumps({"data": {"address": "room1", "name": "x"}}).encode()
            conn.sendall(b"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nConnection: close\r\nContent-Length: %d\r\n\r\n" % len(out) + out)
            conn.close()
        elif path.startswith("/api/v1/ws/room/join"):
            accept = base64.b64encode(hashlib.sha1((headers["sec-websocket-key"] + GUID).encode()).digest()).decode()
            conn.sendall(
                ("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: %s\r\n\r\n" % accept).encode()
            )
            self.conn_count += 1
            self.conns.append(conn)
            buf = bytearray(rest)
            conn.sendall(
                frame(json.dumps({"type": "connect", "content": {"selfConnection": {"address": "dev1", "userId": "Client"}, "roomConnections": []}}))
            )
            while True:
                try:
                    got = read_frame(conn, buf)
                except OSError:
                    return
                if got is None:
                    return
                op, payload = got
                if op == 0x8:
                    return
                if op == 0x1:
                    self.received.append(json.loads(payload))
        else:
            conn.sendall(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
            conn.close()

    def send(self, obj):
        self.conns[-1].sendall(frame(json.dumps(obj)))

    def wait(self, pred, timeout=5.0):
        end = time.time() + timeout
        while time.time() < end:
            for m in list(self.received):
                if pred(m):
                    return m
            time.sleep(0.02)
        raise AssertionError("not received; got %r" % [m.get("type") for m in self.received])

    def close(self):
        self.sock.close()


@pytest.fixture
def server():
    s = FakeServer()
    yield s
    s.close()


def test_room_join_info_and_replay(server):
    c = LogSpyClient(
        LogSpyConfig(enabled=True, server="127.0.0.1:%d" % server.port, project="proj", title="T", secret="s3", fetch_remote_settings=False)
    )
    c.log("info", ["early", "token:", "abc123xyz"])  # before start: dropped
    c.start()
    try:
        info = server.wait(lambda m: m["type"] == "updateRoomInfo")
        tags = info["content"]["info"]["tags"]
        assert tags["group"] == "proj" and tags["title"] == "T" and tags["tracking"] == "on"
        assert info["content"]["info"]["name"].endswith(" logspy-python/0.1.0")
        assert server.create_body == {"useSecret": True, "secret": "s3"}
        path = [p for _, p, _ in server.requests if p.startswith("/api/v1/ws/room/join")][0]
        assert "address=room1" in path and "userId=Client" in path and "forceCreate=true" in path and "useSecret=true" in path

        c.log("info", ["one"])
        c.log("warn", ["token:", "abc123xyz"])
        msg = server.wait(lambda m: m["type"] == "broadcast" and m["content"]["data"]["type"] == "console")
        assert msg["content"]["data"]["data"]["logs"][0]["value"] == "one"
        warn = server.wait(lambda m: m["type"] == "broadcast" and m["content"]["data"]["data"].get("logType") == "warn")
        assert [a["value"] for a in warn["content"]["data"]["data"]["logs"]] == ["token:", "<redacted>"]

        # A debugger joins: client-info is sent and not kept in the history.
        server.send({"type": "join", "content": {"connection": {"address": "dbg1", "userId": "Debugger"}}})
        ci = server.wait(lambda m: m["type"] == "broadcast" and m["content"]["data"]["type"] == "client-info")
        assert ci["content"]["data"]["data"]["sdk"] == "logspy-python"
        assert ci["content"]["data"]["data"]["isDevTools"] is False
        assert ci["content"]["data"]["data"]["ua"] == info["content"]["info"]["name"]
        assert c.history_length == 2

        # debugger-online with an unknown id replays everything.
        server.send({"type": "message", "content": {"from": {"address": "dbg1", "userId": "Debugger"}, "to": {"address": "dev1"}, "data": {"type": "debugger-online", "data": {"latestId": ""}}}})
        server.wait(lambda m: m["type"] == "message")
        time.sleep(0.2)
        replayed = [m for m in server.received if m["type"] == "message"]
        assert len(replayed) == 2 and replayed[0]["content"]["to"]["address"] == "dbg1"
        first_id = replayed[0]["content"]["data"]["data"]["id"]

        # With latestId only the newer ones follow.
        server.received.clear()
        server.send({"type": "message", "content": {"from": {"address": "dbg1"}, "to": {"address": "dev1"}, "data": {"type": "debugger-online", "data": {"latestId": first_id}}}})
        server.wait(lambda m: m["type"] == "message")
        time.sleep(0.2)
        assert len([m for m in server.received if m["type"] == "message"]) == 1

        # A debug command is answered to the sender only, and console.clear() is not.
        server.received.clear()
        server.send({"type": "message", "content": {"from": {"address": "dbg1"}, "to": {"address": "dev1"}, "data": {"type": "debug", "data": "console.clear()"}}})
        server.send({"type": "message", "content": {"from": {"address": "dbg1"}, "to": {"address": "dev1"}, "data": {"type": "debug", "data": "/tracking off"}}})
        server.wait(lambda m: m["type"] == "updateRoomInfo" and m["content"]["info"]["tags"]["tracking"] == "off")
        assert c.is_paused
    finally:
        c.stop()


def test_reconnect_backoff_and_room_kept(server):
    from logspy import client as client_mod

    c = LogSpyClient(LogSpyConfig(enabled=True, server="127.0.0.1:%d" % server.port, fetch_remote_settings=False))
    waits = []
    real_wait = c._stop.wait
    c._stop.wait = lambda t=None: (waits.append(t), real_wait(0.05))[1]
    c.start()
    try:
        server.wait(lambda m: m["type"] == "updateRoomInfo")
        server.conns[-1].shutdown(socket.SHUT_RDWR)  # wakes the blocked reader on Linux too
        server.conns[-1].close()
        end = time.time() + 5
        while server.conn_count < 2 and time.time() < end:
            time.sleep(0.02)
        assert server.conn_count == 2
        assert waits[0] == 2.0
        # The delay was reset by the successful `connect`; the room was kept.
        assert sum(1 for _, p, _ in server.requests if p.startswith("/api/v1/room/create")) == 1
    finally:
        c.stop()


def test_backoff_sequence():
    c = LogSpyClient(LogSpyConfig(enabled=True, server="127.0.0.1:1", fetch_remote_settings=False))
    waits = []
    c._stop.wait = lambda t=None: (waits.append(t), c._stop.is_set())[1]
    # Run the loop with an event that never blocks and stops after 9 rounds.
    orig = c._create_room

    def fail():
        if len(waits) >= 9:
            c._stop.set()
        raise OSError("down")

    c._create_room = fail
    c._run()
    assert waits[:8] == [2.0, 3.0, 4.5, 6.75, 10.125, 15.1875, 22.78125, 30.0]
    assert waits[8] == 30.0


def test_websocket_client_roundtrip(server):
    ws = WebSocket("ws://127.0.0.1:%d/api/v1/ws/room/join?address=a" % server.port)
    ws.connect()
    try:
        first = ws.recv(2.0)
        assert json.loads(first)["type"] == "connect"
        ws.send_text(json.dumps({"type": "big", "content": "x" * 70000}))  # a long masked frame
        ws.send_text(json.dumps({"type": "ping", "content": None}))
        server.wait(lambda m: m["type"] == "big" and len(m["content"]) == 70000)
        server.wait(lambda m: m["type"] == "ping")
    finally:
        ws.close()


def test_network_hooks_do_not_alter_requests(server):
    import http.server

    pytest.importorskip("requests")
    pytest.importorskip("httpx")
    pytest.importorskip("urllib3")

    seen = {}

    class H(http.server.BaseHTTPRequestHandler):
        def do_POST(self):
            n = int(self.headers.get("Content-Length", 0))
            seen["body"] = self.rfile.read(n)
            seen["auth"] = self.headers.get("Authorization")
            out = b'{"ok":true,"token":"zzz999"}'
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(out)))
            self.end_headers()
            self.wfile.write(out)

        def log_message(self, *a):
            pass

    httpd = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    base = "http://127.0.0.1:%d" % httpd.server_address[1]

    c = LogSpyClient(LogSpyConfig(enabled=True, server="127.0.0.1:%d" % server.port, fetch_remote_settings=False))
    c.start()
    try:
        done = network.install_network(c)
        assert set(done) == {"requests", "urllib3", "httpx"}
        import httpx
        import requests

        r = requests.post(base + "/a?token=qq1&x=1", data='{"password":"hunter2"}', headers={"Authorization": "Bearer abcdef123456", "Content-Type": "application/json"})
        assert r.json() == {"ok": True, "token": "zzz999"}
        assert seen["body"] == b'{"password":"hunter2"}' and seen["auth"] == "Bearer abcdef123456"
        h = httpx.post(base + "/b", content='{"password":"hunter2"}', headers={"Authorization": "Bearer abcdef123456", "Content-Type": "application/json"})
        assert h.json()["ok"] is True and seen["auth"] == "Bearer abcdef123456"
        import urllib3

        u = urllib3.PoolManager().request("POST", base + "/c", body=b'{"pin":"1234"}', headers={"Content-Type": "application/json"})
        assert u.status == 200 and seen["body"] == b'{"pin":"1234"}'

        items = [m["data"] for m in c._history.since("") if m["type"] == "network"]
        done_items = [i for i in items if i["readyState"] == 4]
        assert len(done_items) == 3, [i["url"] for i in items]  # no double record via urllib3
        assert {i["readyState"] for i in items} == {1, 2, 4}
        dump = json.dumps(items)
        assert "hunter2" not in dump and "abcdef123456" not in dump and "zzz999" not in dump and "qq1" not in dump
        assert '"pin\\": \\"<redacted>' in dump.replace('"', '\\"') or "<redacted>" in dump
        ids = {i["id"] for i in items}
        assert len(ids) == 3
        # A hook that fails inside LOGSPY must not break the request.
        c.network = lambda item: (_ for _ in ()).throw(RuntimeError("x"))  # type: ignore
        assert requests.post(base + "/d", data="a").status_code == 200
    finally:
        network.uninstall_network()
        c.stop()
        httpd.shutdown()
