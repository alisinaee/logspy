"""Optional network capture for ``requests``, ``urllib3`` and ``httpx``.

The hooks wrap the library's send function, read what passes and call the
original with the same arguments. They never change a request or a response,
never consume a stream and never raise into the app."""

from __future__ import annotations

import threading
import time
from typing import Any, Callable, Dict, List, Optional, Tuple

from .client import LogSpyClient, in_logspy
from .protocol import random_id

_TEXTUAL = ("json", "text", "xml", "urlencoded", "javascript", "html", "yaml", "csv")
_state = threading.local()
_installed: Dict[str, Tuple[Any, str, Any]] = {}
_lock = threading.Lock()


def _ms() -> int:
    return int(time.time() * 1000)


def _body_text(data: Any, content_type: str) -> Any:
    """What can be recorded of a body without consuming it."""
    if data is None or data == b"" or data == "":
        return None
    if isinstance(data, str):
        return data
    if isinstance(data, (bytes, bytearray)):
        ctype = (content_type or "").lower()
        if any(t in ctype for t in _TEXTUAL) and "multipart" not in ctype:
            return bytes(data).decode("utf-8", errors="replace")
        return "(binary, %d B)" % len(data)
    return "(stream)"


def _ctype(headers: Optional[List[Tuple[str, str]]]) -> str:
    for name, value in headers or []:
        if str(name).lower() == "content-type":
            return str(value)
    return ""


def _pairs(headers: Any) -> List[Tuple[str, str]]:
    try:
        if hasattr(headers, "items"):
            return [(str(k), str(v)) for k, v in headers.items()]
        return [(str(k), str(v)) for k, v in headers or []]
    except Exception:
        return []


class Tracker:
    """One request, sent again for each state (1 opened, 2 headers, 4 done)."""

    def __init__(self, client: LogSpyClient, method: str, url: str, headers: Any, body: Any) -> None:
        self.client = client
        self.start = _ms()
        req_headers = _pairs(headers)
        self.item: Dict[str, Any] = {
            "id": random_id(),
            "method": str(method).upper(),
            "url": str(url),
            "requestType": "fetch",
            "requestHeader": req_headers,
            "requestPayload": _body_text(body, _ctype(req_headers)),
            "postData": None,
            "withCredentials": False,
            "status": 0,
            "statusText": "",
            "readyState": 1,
            "response": None,
            "responseReason": None,
            "responseType": "",
            "responseHeader": None,
            "startTime": self.start,
            "endTime": 0,
            "costTime": 0,
        }
        self.item["postData"] = self.item["requestPayload"] if isinstance(self.item["requestPayload"], str) else None
        self._emit()

    def _emit(self) -> None:
        self.client.network(dict(self.item))

    def headers(self, status: int, reason: str, headers: Any) -> None:
        self.item.update(status=int(status), statusText=reason or "", readyState=2, responseHeader=_pairs(headers))
        self._emit()

    def done(self, body: Any) -> None:
        end = _ms()
        ctype = _ctype(self.item.get("responseHeader"))
        self.item.update(
            readyState=4,
            endTime=end,
            costTime=end - self.start,
            response=_body_text(body, ctype),
            responseType=ctype.split(";")[0].strip(),
        )
        self._emit()

    def failed(self, exc: BaseException) -> None:
        end = _ms()
        reason = "%s: %s" % (type(exc).__name__, exc)
        if self.item["readyState"] >= 2 and self.item["status"]:
            reason += " (after %s %s)" % (self.item["status"], self.item["statusText"])
        self.item.update(status=0, readyState=4, endTime=end, costTime=end - self.start, responseReason=reason)
        self._emit()


def _safe(fn: Callable[[], Any]) -> Any:
    try:
        return fn()
    except Exception:
        return None


def _begin(client: LogSpyClient, method: Any, url: Any, headers: Any, body: Any) -> Optional[Tracker]:
    if in_logspy() or not client.is_enabled or client.is_paused:
        return None
    return _safe(lambda: Tracker(client, method, url, headers, body))


# -- requests -------------------------------------------------------------
def _patch_requests(client: LogSpyClient) -> bool:
    import requests  # type: ignore

    original = requests.Session.send

    def send(self: Any, request: Any, **kwargs: Any) -> Any:
        if getattr(_state, "busy", False):
            return original(self, request, **kwargs)
        tracker = _begin(client, request.method, request.url, request.headers, request.body)
        _state.busy = True
        try:
            response = original(self, request, **kwargs)
        except BaseException as exc:
            if tracker is not None:
                _safe(lambda: tracker.failed(exc))
            raise
        finally:
            _state.busy = False
        if tracker is not None:

            def record() -> None:
                tracker.headers(response.status_code, getattr(response, "reason", ""), response.headers)
                content = response.__dict__.get("_content", False)
                tracker.done(content if content is not False else "(stream)")

            _safe(record)
        return response

    send.__logspy_original__ = original  # type: ignore[attr-defined]
    requests.Session.send = send  # type: ignore[method-assign]
    _installed["requests"] = (requests.Session, "send", original)
    return True


# -- urllib3 --------------------------------------------------------------
def _patch_urllib3(client: LogSpyClient) -> bool:
    import urllib3.connectionpool as cp  # type: ignore

    original = cp.HTTPConnectionPool.urlopen

    def urlopen(self: Any, method: Any, url: Any, body: Any = None, headers: Any = None, *args: Any, **kwargs: Any) -> Any:
        if getattr(_state, "busy", False):
            return original(self, method, url, body, headers, *args, **kwargs)
        full = url
        if isinstance(url, str) and not url.lower().startswith(("http://", "https://")):
            full = "%s://%s:%s%s" % (getattr(self, "scheme", "http"), self.host, self.port, url)
        merged = headers if headers is not None else getattr(self, "headers", None)
        tracker = _begin(client, method, full, merged, body)
        _state.busy = True
        try:
            response = original(self, method, url, body, headers, *args, **kwargs)
        except BaseException as exc:
            if tracker is not None:
                _safe(lambda: tracker.failed(exc))
            raise
        finally:
            _state.busy = False
        if tracker is not None:

            def record() -> None:
                tracker.headers(response.status, getattr(response, "reason", ""), response.headers)
                data = getattr(response, "_body", None)
                tracker.done(data if data is not None else "(stream)")

            _safe(record)
        return response

    cp.HTTPConnectionPool.urlopen = urlopen  # type: ignore[method-assign]
    _installed["urllib3"] = (cp.HTTPConnectionPool, "urlopen", original)
    return True


# -- httpx ----------------------------------------------------------------
def _httpx_request_body(request: Any) -> Any:
    try:
        return request.__dict__.get("_content")
    except Exception:
        return None


def _httpx_record(tracker: Tracker, response: Any) -> None:
    tracker.headers(response.status_code, getattr(response, "reason_phrase", ""), response.headers)
    content = response.__dict__.get("_content")
    tracker.done(content if content is not None else "(stream)")


def _patch_httpx(client: LogSpyClient) -> bool:
    import httpx  # type: ignore

    original = httpx.Client.send
    original_async = httpx.AsyncClient.send

    def send(self: Any, request: Any, *args: Any, **kwargs: Any) -> Any:
        tracker = _begin(client, request.method, str(request.url), request.headers, _httpx_request_body(request))
        try:
            response = original(self, request, *args, **kwargs)
        except BaseException as exc:
            if tracker is not None:
                _safe(lambda: tracker.failed(exc))
            raise
        if tracker is not None:
            _safe(lambda: _httpx_record(tracker, response))
        return response

    async def send_async(self: Any, request: Any, *args: Any, **kwargs: Any) -> Any:
        tracker = _begin(client, request.method, str(request.url), request.headers, _httpx_request_body(request))
        try:
            response = await original_async(self, request, *args, **kwargs)
        except BaseException as exc:
            if tracker is not None:
                _safe(lambda: tracker.failed(exc))
            raise
        if tracker is not None:
            _safe(lambda: _httpx_record(tracker, response))
        return response

    httpx.Client.send = send  # type: ignore[method-assign]
    httpx.AsyncClient.send = send_async  # type: ignore[method-assign]
    _installed["httpx"] = (httpx.Client, "send", original)
    _installed["httpx-async"] = (httpx.AsyncClient, "send", original_async)
    return True


_PATCHERS = {"requests": _patch_requests, "urllib3": _patch_urllib3, "httpx": _patch_httpx}


def install_network(client: LogSpyClient, libraries: Optional[List[str]] = None) -> List[str]:
    """Hooks the HTTP libraries that are installed. Returns the names hooked."""
    done: List[str] = []
    with _lock:
        for name in libraries or list(_PATCHERS):
            if name in _installed or name not in _PATCHERS:
                continue
            try:
                if _PATCHERS[name](client):
                    done.append(name)
            except Exception:
                continue
    if done:
        client.network_captured = True
    return done


def uninstall_network() -> None:
    with _lock:
        for owner, attr, original in list(_installed.values()):
            try:
                setattr(owner, attr, original)
            except Exception:
                pass
        _installed.clear()
