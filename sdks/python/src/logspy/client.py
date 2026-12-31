"""The LOGSPY client: room, socket, heartbeat, reconnect, history replay."""

from __future__ import annotations

import json
import platform
import sys
import threading
import time
import urllib.request
from typing import Any, Callable, Dict, List, Optional, Tuple

from .atoms import AtomRegistry
from .buffer import RingBuffer
from .config import DEFAULT_MAX_BODY_BYTES, LogSpyConfig
from .protocol import (
    SDK_ID,
    build_join_ws_url,
    build_room_create_url,
    current_platform,
    format_device_name,
    format_route_marker,
    normalize_server_address,
    random_id,
    settings_url,
)
from .redact import REDACTED, Scrubber
from .version import LOGSPY_PY_VERSION
from .ws import WebSocket

HEARTBEAT_S = 5.0
HEARTBEAT_TIMEOUT_S = 10.0
INITIAL_RETRY_S = 2.0
MAX_RETRY_S = 30.0
RETRY_FACTOR = 1.5
BODY_PREVIEW_BYTES = 200 * 1024
LEVELS = ("debug", "log", "info", "warn", "error")

_guard = threading.local()


def in_logspy() -> bool:
    """True while LOGSPY itself is working (so hooks do not record its calls)."""
    return bool(getattr(_guard, "active", False))


class _Guard:
    def __enter__(self) -> None:
        self.prev = getattr(_guard, "active", False)
        _guard.active = True

    def __exit__(self, *exc: Any) -> None:
        _guard.active = self.prev


def _now_ms() -> int:
    return int(time.time() * 1000)


class LogSpyClient:
    def __init__(self, config: LogSpyConfig) -> None:
        self.config = config
        self._scrubber: Optional[Scrubber] = None
        self._atoms: Optional[AtomRegistry] = None
        self._history: Optional[RingBuffer] = None
        self._client_id = random_id()
        os_name, os_version = current_platform()
        self.device_name = format_device_name(os_name, os_version)
        self._lock = threading.RLock()
        self._thread: Optional[threading.Thread] = None
        self._stop = threading.Event()
        self._ws: Optional[WebSocket] = None
        self._room: Optional[str] = None
        self._self_conn: Optional[Dict[str, Any]] = None
        self._debugger: Optional[Dict[str, Any]] = None
        self._retry_delay = INITIAL_RETRY_S
        self._last_sent = time.monotonic()
        self._paused = False
        self._user: Optional[str] = None
        self._traits: Optional[Dict[str, str]] = None
        self._storage_provider: Optional[Callable[[], Dict[str, Any]]] = None
        self.network_captured = False
        self.route = ""

    # -- state -----------------------------------------------------------
    @property
    def is_enabled(self) -> bool:
        return self.config.is_active

    @property
    def is_running(self) -> bool:
        return self._thread is not None and self._thread.is_alive() and not self._stop.is_set()

    @property
    def is_paused(self) -> bool:
        return self._paused

    @property
    def history_length(self) -> int:
        return len(self._history) if self._history is not None else 0

    @property
    def room_address(self) -> Optional[str]:
        return self._room

    @property
    def scrubber(self) -> Optional[Scrubber]:
        return self._scrubber

    def set_storage_provider(self, provider: Optional[Callable[[], Dict[str, Any]]]) -> None:
        self._storage_provider = provider

    # -- lifecycle -------------------------------------------------------
    def start(self) -> None:
        try:
            if not self.is_enabled or self.is_running:
                return
            c = self.config
            self._scrubber = Scrubber(c.redact_headers, c.redact_body_keys, c.redact_query_params, c.redact_patterns)
            self._atoms = AtomRegistry(self._scrubber)
            self._history = RingBuffer()
            self._paused = c.tracking == "on-demand"
            self._retry_delay = INITIAL_RETRY_S
            self._stop.clear()
            self._thread = threading.Thread(target=self._run, name="logspy", daemon=True)
            self._thread.start()
        except Exception:
            pass

    def stop(self) -> None:
        try:
            self._stop.set()
            ws = self._ws
            if ws is not None:
                ws.close()
            self._ws = None
        except Exception:
            pass

    def pause(self) -> None:
        self._paused = True
        self._send_room_info()

    def resume(self) -> None:
        self._paused = False
        self._send_room_info()

    def identify(self, user: str, traits: Optional[Dict[str, str]] = None) -> None:
        self._user = user
        self._traits = traits
        self._send_room_info()

    # -- recording -------------------------------------------------------
    def log(self, level: str, args: List[Any], url: str = "") -> None:
        if not self.is_enabled or self._paused or self._scrubber is None or in_logspy():
            return
        try:
            with _Guard():
                assert self._atoms is not None
                logs = [self._atoms.to_atom(a) for a in self._scrubber.parts(args)]
                self._console(level if level in LEVELS else "log", logs, url or self.route)
        except Exception:
            pass

    def _console(self, level: str, logs: List[Dict[str, Any]], url: str, broadcast: bool = True) -> Dict[str, Any]:
        scrubber = self._scrubber or Scrubber()
        msg = {
            "role": "client",
            "type": "console",
            "data": {"id": random_id(), "logType": level, "logs": logs, "time": _now_ms(), "url": scrubber.text(url)},
        }
        if broadcast:
            self._broadcast(msg)
        return msg

    def set_route(self, operation: str, kind: str, name: str, address: str) -> None:
        """Records a page/screen change (a ``[ROUTE]`` marker)."""
        if not self.is_enabled or self._paused or self._scrubber is None:
            return
        try:
            with _Guard():
                # Each part on its own: read as one text, a secret at the end of
                # the address would take the separators after it along.
                value = format_route_marker(operation, kind, self._scrubber.text(name), self._scrubber.text(address))
                if operation != "pop":
                    self.route = address
                self._console("debug", [{"id": random_id(), "type": "string", "value": value}], address)
        except Exception:
            pass

    def network(self, item: Dict[str, Any]) -> None:
        """Records one ``RequestItem`` state (readyState 1, 2 or 4, same ``id``)."""
        if not self.is_enabled or self._paused or self._scrubber is None:
            return
        try:
            with _Guard():
                self._network(item)
        except Exception:
            pass

    @staticmethod
    def _content_type(headers: Optional[List[Tuple[str, str]]]) -> str:
        for name, value in headers or []:
            if str(name).lower() == "content-type":
                return str(value)
        return ""

    def _body(self, value: Any, content_type: str) -> Tuple[Any, Optional[Dict[str, Any]]]:
        scrubber = self._scrubber
        assert scrubber is not None
        if value is None:
            return None, None
        if isinstance(value, (bytes, bytearray)):
            return "(binary, %d B)" % len(value), None
        if not isinstance(value, str):
            return scrubber.value(value), None
        maximum = max(0, self.config.max_body_bytes if self.config.max_body_bytes is not None else DEFAULT_MAX_BODY_BYTES)
        total = len(value.encode("utf-8", errors="replace")) if len(value) * 3 > maximum else 0
        if total <= maximum:
            return scrubber.body(value, content_type), None
        start = value.encode("utf-8", errors="replace")[: min(maximum, BODY_PREVIEW_BYTES)]
        kept = start.decode("utf-8", errors="ignore")
        return scrubber.body(kept, content_type), {"kept": len(start), "total": total}

    def _network(self, item: Dict[str, Any]) -> None:
        scrubber = self._scrubber
        assert scrubber is not None
        req_type = self._content_type(item.get("requestHeader"))
        res_type = item.get("responseType") or self._content_type(item.get("responseHeader"))
        request, request_cut = self._body(item.get("requestPayload"), req_type)
        response, response_cut = self._body(item.get("response"), res_type)
        safe = dict(item)
        safe["url"] = scrubber.url(str(item.get("url", "")))
        if item.get("requestHeader") is not None:
            safe["requestHeader"] = [list(h) for h in scrubber.headers(item["requestHeader"])]
        if item.get("responseHeader") is not None:
            safe["responseHeader"] = [list(h) for h in scrubber.headers(item["responseHeader"])]
        safe["requestPayload"] = request
        post = item.get("postData")
        safe["postData"] = None if post is None else str(self._body(post, req_type)[0])
        safe["response"] = response
        safe["statusText"] = scrubber.text(str(item.get("statusText", "")))
        reason = item.get("responseReason")
        safe["responseReason"] = None if reason is None else scrubber.text(str(reason))
        if request_cut:
            safe["requestTruncated"] = request_cut
        if response_cut:
            safe["responseTruncated"] = response_cut
        self._broadcast({"role": "client", "type": "network", "data": safe})

    # -- messages --------------------------------------------------------
    def _broadcast(self, message: Dict[str, Any]) -> None:
        if self._history is not None:
            self._history.push(message)
        self._send({"type": "broadcast", "content": {"data": message}})

    def _send_message(self, to: Dict[str, Any], message: Dict[str, Any]) -> None:
        if not self._self_conn:
            return
        self._send({"type": "message", "content": {"data": message, "from": self._self_conn, "to": to}})

    def _send(self, frame: Dict[str, Any]) -> None:
        try:
            ws = self._ws
            if ws is None:
                return
            ws.send_text(json.dumps(frame, default=str, ensure_ascii=False))
            self._last_sent = time.monotonic()
        except Exception:
            pass

    def _tags(self) -> Dict[str, str]:
        c = self.config
        tags = {"title": c.title or "Python App", "name": self.device_name, "group": c.project or "default"}
        if c.remote_control:
            tags["tracking"] = "off" if self._paused else "on"
        scrubber = self._scrubber or Scrubber()
        if self._user:
            tags["user"] = scrubber.text(self._user)
        if self._traits:
            tags["traits"] = json.dumps(scrubber.value(self._traits), ensure_ascii=False)
        return tags

    def _send_room_info(self) -> None:
        try:
            self._send(
                {
                    "type": "updateRoomInfo",
                    "content": {"info": {"name": self.device_name, "group": self.config.project or "default", "tags": self._tags()}},
                }
            )
        except Exception:
            pass

    def _send_client_info(self) -> None:
        plugins = ["ConsolePlugin"]
        if self.network_captured:
            plugins.append("NetworkPlugin")
        plugins.append("SystemPlugin")
        if self._storage_provider is not None:
            plugins.append("StoragePlugin")
        info = {"sdk": SDK_ID, "isDevTools": False, "ua": self.device_name, "plugins": plugins}
        # Transient: not kept in the history.
        self._send({"type": "broadcast", "content": {"data": {"role": "client", "type": "client-info", "data": info}}})

    def _system_message(self) -> Dict[str, Any]:
        os_name, os_version = current_platform()
        details = {
            "device": {"machine": platform.machine(), "node": "", "processor": platform.processor()},
            "os": {"name": os_name, "version": os_version},
            "app": {"runtime": platform.python_implementation(), "version": platform.python_version()},
            "sdk": {"name": SDK_ID, "version": LOGSPY_PY_VERSION},
        }
        return {
            "role": "client",
            "type": "system",
            "data": {
                "id": random_id(),
                "system": {"ua": self.device_name, "platform": os_name, "details": details},
                "features": {},
            },
        }

    # -- connection ------------------------------------------------------
    def _run(self) -> None:
        with _Guard():
            if self.config.fetch_remote_settings:
                self._fetch_settings()
            while not self._stop.is_set():
                opened = False
                got_connect = False
                try:
                    if not self._room:
                        self._room = self._create_room()
                    if self._room:
                        url = build_join_ws_url(self.config.server, self.config.ssl, self._room, self._client_id, self.config.secret)
                        ws = WebSocket(url)
                        ws.connect()
                        opened = True
                        self._ws = ws
                        got_connect = self._read_loop(ws)
                except Exception:
                    pass
                finally:
                    ws = self._ws
                    self._ws = None
                    self._self_conn = None
                    self._debugger = None
                    try:
                        if ws is not None:
                            ws.close()
                    except Exception:
                        pass
                if opened and not got_connect:
                    # The socket ended before `connect`: forget the room.
                    self._room = None
                if self._stop.is_set():
                    break
                wait = self._retry_delay
                self._retry_delay = min(self._retry_delay * RETRY_FACTOR, MAX_RETRY_S)
                self._stop.wait(wait)

    def _create_room(self) -> Optional[str]:
        c = self.config
        url = build_room_create_url(c.server, c.ssl, self.device_name, c.project or "default", c.title or "Python App")
        secret = c.secret or ""
        body = json.dumps({"useSecret": bool(secret), "secret": secret}).encode()
        req = urllib.request.Request(url, data=body, method="POST", headers={"Content-Type": "application/json"})
        with urllib.request.urlopen(req, timeout=10) as res:
            data = json.loads(res.read().decode("utf-8", errors="replace"))
        address = (data.get("data") or {}).get("address") if isinstance(data, dict) else None
        return address if isinstance(address, str) and address else None

    def _fetch_settings(self) -> None:
        try:
            c = self.config
            headers = {"X-LogSpy-Key": c.ingest_key} if c.ingest_key else {}
            req = urllib.request.Request(settings_url(c.server, c.ssl, c.project or "default"), headers=headers)
            with urllib.request.urlopen(req, timeout=5) as res:
                body = json.loads(res.read().decode("utf-8", errors="replace"))
            data = body.get("data") or {}
            privacy = (data.get("settings") or {}).get("privacy") or {}
            if self._scrubber is not None:
                self._scrubber.extend(privacy.get("headers") or [], privacy.get("keys") or [])
        except Exception:
            pass

    def _read_loop(self, ws: WebSocket) -> bool:
        """Reads frames until the socket fails. True when `connect` was seen."""
        got_connect = False
        now = time.monotonic()
        last_recv = now
        self._last_sent = now
        while not self._stop.is_set():
            try:
                raw = ws.recv(0.5)
            except Exception:
                break
            now = time.monotonic()
            if raw is not None:
                last_recv = now
                if raw:
                    try:
                        if self._handle_frame(raw):
                            got_connect = True
                    except _Reconnect:
                        break
                    except Exception:
                        pass
                continue
            if now - last_recv > HEARTBEAT_TIMEOUT_S:
                break
            if now - max(last_recv, self._last_sent) >= HEARTBEAT_S:
                self._send({"type": "ping", "content": None})
                self._last_sent = now
        return got_connect

    def _handle_frame(self, raw: str) -> bool:
        try:
            frame = json.loads(raw)
        except Exception:
            return False
        if not isinstance(frame, dict) or not isinstance(frame.get("type"), str):
            return False
        content = frame.get("content")
        if not isinstance(content, dict):
            content = {}
        kind = frame["type"]
        if kind == "connect":
            self._retry_delay = INITIAL_RETRY_S
            self._self_conn = content.get("selfConnection")
            conns = content.get("roomConnections")
            dbg = None
            if isinstance(conns, list):
                dbg = next((c for c in conns if isinstance(c, dict) and c.get("userId") == "Debugger"), None)
            self._debugger = dbg
            self._send_room_info()
            if dbg:
                self._send_client_info()
            return True
        if kind == "join":
            conn = content.get("connection")
            if isinstance(conn, dict) and conn.get("userId") == "Debugger":
                self._debugger = conn
                self._send_client_info()
        elif kind == "leave":
            conn = content.get("connection")
            if isinstance(conn, dict) and conn.get("userId") == "Debugger":
                self._debugger = None
        elif kind == "message":
            to = content.get("to")
            me = self._self_conn or {}
            if me.get("address") and isinstance(to, dict) and to.get("address") and to["address"] != me["address"]:
                return False
            sender = content.get("from")
            data = content.get("data")
            if isinstance(sender, dict) and isinstance(data, dict) and data.get("type"):
                try:
                    self._handle_request(sender, data)
                except Exception:
                    pass
        elif kind in ("close", "error"):
            raise _Reconnect()
        return False

    def _handle_request(self, sender: Dict[str, Any], request: Dict[str, Any]) -> None:
        kind = request.get("type")
        data = request.get("data")
        if kind == "debugger-online":
            latest = data.get("latestId") if isinstance(data, dict) else ""
            if self._history is not None:
                for msg in self._history.since(latest if isinstance(latest, str) else ""):
                    self._send_message(sender, msg)
        elif kind == "refresh":
            if data == "system":
                self._send_message(sender, self._system_message())
            elif data in ("AppStorage", "asyncStorage", "mpStorage") and self._storage_provider and not self._paused:
                self._send_message(sender, self._storage_message())
        elif kind == "atom-detail":
            atom_id = data if isinstance(data, str) else (data.get("id") if isinstance(data, dict) else "")
            if isinstance(atom_id, str) and atom_id and self._atoms is not None:
                self._send_message(sender, {"role": "client", "type": "atom-detail-" + atom_id, "data": self._atoms.resolve_detail(atom_id)})
        elif kind == "atom-getter":
            atom_id = data.get("id") if isinstance(data, dict) else ""
            if isinstance(atom_id, str) and atom_id:
                self._send_message(
                    sender,
                    {"role": "client", "type": "atom-getter-" + atom_id, "data": {"id": random_id(), "type": "null", "value": None}},
                )
        elif kind == "debug":
            self._handle_debug(sender, data if isinstance(data, str) else "")

    def _storage_message(self) -> Dict[str, Any]:
        scrubber = self._scrubber or Scrubber()
        items = []
        values = self._storage_provider() if self._storage_provider else {}
        for name in sorted(values, key=str):
            value = "" if values[name] is None else str(values[name])
            if str(name).startswith("logspy."):
                continue
            items.append(
                {
                    "name": scrubber.text(str(name)),
                    "value": REDACTED if value != "" and scrubber.is_secret(str(name)) else scrubber.text(value),
                }
            )
        return {"role": "client", "type": "storage", "data": {"id": random_id(), "type": "AppStorage", "action": "get", "data": items}}

    def _reply(self, sender: Dict[str, Any], level: str, text: str) -> None:
        atom = {"id": random_id(), "type": "string", "value": (self._scrubber or Scrubber()).text(text)}
        self._send_message(sender, self._console(level, [atom], "", broadcast=False))

    def _handle_debug(self, sender: Dict[str, Any], text: str) -> None:
        text = text.strip()
        if text == "console.clear()":
            return
        if not text.startswith("/"):
            self._reply(sender, "warn", "Python cannot run code sent from the panel.")
            return
        parts = text.split()
        cmd = parts[0].lower()
        if cmd == "/help":
            self._reply(sender, "info", "Commands: /help, /status, /tracking on|off")
        elif cmd == "/status":
            tracking = "off" if self._paused else "on"
            self._reply(sender, "info", "tracking: %s\nuser: %s\nroute: %s" % (tracking, self._user or "-", self.route or "-"))
        elif cmd == "/tracking" and len(parts) == 2 and parts[1] in ("on", "off"):
            if not self.config.remote_control:
                self._reply(sender, "error", "This app has turned remote control off.")
                return
            self._paused = parts[1] == "off"
            self._send_room_info()
            self._reply(sender, "info", "tracking: " + parts[1])
        else:
            self._reply(sender, "error", "Unknown or unsupported command: " + cmd)


class _Reconnect(Exception):
    pass
