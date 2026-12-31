"""Wire protocol v1 helpers: ids, URLs, the room name, route markers."""

from __future__ import annotations

import platform
import random
import string
import sys
import time
from typing import Optional, Tuple
from urllib.parse import urlencode

from .version import LOGSPY_PY_VERSION

SDK_ID = "logspy-python"
_CHARS = string.digits + string.ascii_lowercase
_rng = random.SystemRandom()


def random_id(length: int = 11) -> str:
    return "".join(_rng.choice(_CHARS) for _ in range(length))


def normalize_server_address(server: str, ssl: Optional[bool] = None) -> Tuple[str, bool]:
    trimmed = server.strip().rstrip("/")
    if trimmed.startswith("https://"):
        return trimmed[len("https://"):], True if ssl is None else ssl
    if trimmed.startswith("http://"):
        return trimmed[len("http://"):], False if ssl is None else ssl
    return trimmed, False if ssl is None else ssl


def current_platform() -> Tuple[str, str]:
    """``(os, osVersion)`` for the room name."""
    try:
        system = platform.system()
        if sys.platform == "ios":
            return "ios", platform.release() or "0"
        if system == "Darwin":
            return "macos", platform.mac_ver()[0] or "0"
        if system == "Windows":
            return "windows", platform.release() or "0"
        if system == "Linux":
            return "linux", platform.release() or "0"
    except Exception:
        pass
    return "linux", "0"


def format_device_name(os_name: str, os_version: str = "0", version: str = LOGSPY_PY_VERSION, sdk: str = SDK_ID) -> str:
    clean = (os_version or "").strip().replace(" ", "") or "0"
    return "%s/%s %s/%s" % (os_name.strip().lower(), clean, sdk, version)


def build_room_create_url(server: str, ssl: Optional[bool], device_name: str, project: str, title: str) -> str:
    api, secure = normalize_server_address(server, ssl)
    query = urlencode({"name": device_name, "group": project, "title": title})
    return "%s://%s/api/v1/room/create?%s" % ("https" if secure else "http", api, query)


def build_join_ws_url(server: str, ssl: Optional[bool], address: str, client_id: str, secret: Optional[str]) -> str:
    api, secure = normalize_server_address(server, ssl)
    secret = secret or ""
    query = urlencode(
        {
            "address": address,
            "name": "client:" + client_id,
            "userId": "Client",
            "forceCreate": "true",
            "useSecret": "true" if secret else "false",
            "secret": secret,
        }
    )
    return "%s://%s/api/v1/ws/room/join?%s" % ("wss" if secure else "ws", api, query)


def settings_url(server: str, ssl: Optional[bool], project: str) -> str:
    from urllib.parse import quote

    api, secure = normalize_server_address(server, ssl)
    return "%s://%s/api/v1/settings?project=%s" % ("https" if secure else "http", api, quote(project, safe=""))


def format_route_marker(operation: str, kind: str, name: str, address: str, time_ms: Optional[int] = None) -> str:
    ts = int(time.time() * 1000) if time_ms is None else time_ms
    return "\x1f".join(["[ROUTE]", operation, kind, name, address, "", str(ts)])
