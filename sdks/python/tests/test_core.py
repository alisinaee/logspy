import logging
import sys
import threading

from logspy import LogSpyClient, LogSpyConfig, LogSpyHandler
from logspy import capture, core, network
from logspy.atoms import AtomRegistry
from logspy.buffer import RingBuffer
from logspy.protocol import (
    build_join_ws_url,
    build_room_create_url,
    format_device_name,
    format_route_marker,
    normalize_server_address,
)
from logspy.redact import Scrubber
from logspy.version import LOGSPY_PY_VERSION


def test_version_and_device_name():
    assert LOGSPY_PY_VERSION == "0.1.0"
    assert format_device_name("macos", "15.1", "0.1.0") == "macos/15.1 logspy-python/0.1.0"
    assert format_device_name("linux", "") == "linux/0 logspy-python/" + LOGSPY_PY_VERSION


def test_urls():
    assert normalize_server_address("https://h:1/", None) == ("h:1", True)
    assert normalize_server_address("h:1", None) == ("h:1", False)
    url = build_room_create_url("h:6752", None, "linux/0 logspy-python/0.1.0", "proj", "T i")
    assert url.startswith("http://h:6752/api/v1/room/create?name=linux%2F0+logspy-python%2F0.1.0&group=proj&title=T+i")
    ws = build_join_ws_url("h:6752", True, "addr", "abc", "s3")
    assert ws.startswith("wss://h:6752/api/v1/ws/room/join?address=addr&name=client%3Aabc&userId=Client&forceCreate=true&useSecret=true&secret=s3")
    assert format_route_marker("push", "page", "Home", "/", 5) == "[ROUTE]\x1fpush\x1fpage\x1fHome\x1f/\x1f\x1f5"


def test_ring_buffer_replay():
    b = RingBuffer(max_items=3)
    for i in range(5):
        b.push({"data": {"id": str(i)}})
    assert [m["data"]["id"] for m in b.since("")] == ["2", "3", "4"]
    assert [m["data"]["id"] for m in b.since("3")] == ["4"]
    assert [m["data"]["id"] for m in b.since("nope")] == ["2", "3", "4"]
    assert b.since("4") == []


def test_ring_buffer_byte_cap():
    b = RingBuffer(max_items=100, max_bytes=300)
    for i in range(20):
        b.push({"data": {"id": str(i), "pad": "x" * 50}})
    assert 0 < len(b) < 20 and b.size_bytes <= 300


def test_atoms():
    a = AtomRegistry(Scrubber())
    assert a.to_atom(None)["type"] == "null"
    assert a.to_atom(True) | {"id": 0} == {"id": 0, "type": "boolean", "value": True}
    assert a.to_atom(float("nan"))["value"] == "NaN"
    assert a.to_atom(2 ** 60)["value"] == "%dn" % 2 ** 60
    assert a.to_atom("token=abc123")["value"] == "token=<redacted>"
    atom = a.to_atom({"password": "x", "n": 1})
    assert atom["type"] == "atom" and "<redacted>" in atom["value"]
    detail = a.resolve_detail(atom["__atomId"])
    assert detail["password"]["value"] == "<redacted>" and detail["n"]["value"] == 1
    try:
        raise ValueError("boom")
    except ValueError as e:
        assert "ValueError: boom" in a.to_atom(e)["value"]


def test_disabled_is_inert():
    before = threading.active_count()
    handlers = list(logging.getLogger().handlers)
    hook = sys.excepthook
    assert core.start(LogSpyConfig(enabled=False, server="h:1")) is None
    assert core.start(LogSpyConfig(enabled=True, server="  ")) is None
    assert threading.active_count() == before
    assert logging.getLogger().handlers == handlers and sys.excepthook is hook
    c = LogSpyClient(LogSpyConfig())
    c.start()
    c.log("log", ["x"])
    assert not c.is_running and c.history_length == 0 and c._history is None


def make_client(**kw):
    # A server nobody listens on: it only retries, and keeps what it records.
    c = LogSpyClient(LogSpyConfig(enabled=True, server="127.0.0.1:1", fetch_remote_settings=False, **kw))
    c.start()
    return c


def test_logging_handler_and_redaction():
    c = make_client()
    try:
        log = logging.getLogger("t.handler")
        log.propagate = False
        log.setLevel(logging.DEBUG)
        log.addHandler(LogSpyHandler(c))
        log.info("hello %s", "world")
        log.warning("token: %s", "abc123xyz")
        try:
            raise RuntimeError("bad")
        except RuntimeError:
            log.exception("failed password=hunter2")
        msgs = c._history.since("")
        kinds = [m["data"]["logType"] for m in msgs]
        assert kinds == ["info", "warn", "error"]
        assert msgs[0]["data"]["logs"][0]["value"] == "hello world"
        assert msgs[1]["data"]["logs"][0]["value"] == "token: <redacted>"
        assert "hunter2" not in json_dump(msgs[2])
        assert msgs[2]["data"]["logs"][1]["type"] == "error"
    finally:
        c.stop()


def json_dump(x):
    import json

    return json.dumps(x)


def test_pause_and_on_demand():
    c = make_client(tracking="on-demand")
    try:
        c.log("log", ["hidden"])
        assert c.history_length == 0
        c.resume()
        c.log("log", ["seen"])
        assert c.history_length == 1
        assert c._tags()["tracking"] == "on"
    finally:
        c.stop()
    c2 = make_client(remote_control=False)
    try:
        assert "tracking" not in c2._tags()
    finally:
        c2.stop()


def test_excepthooks_record_and_chain_and_never_raise():
    c = make_client()
    calls = []
    old_hook = sys.excepthook
    old_thread = threading.excepthook
    sys.excepthook = lambda *a: calls.append("prev")
    try:
        assert capture.install_excepthooks(c)
        try:
            raise KeyError("k")
        except KeyError:
            sys.excepthook(*sys.exc_info())
        assert calls == ["prev"]
        assert c._history.since("")[0]["data"]["logType"] == "error"

        threading.excepthook = lambda args: None  # replaced by ours below
    finally:
        capture.uninstall()
        sys.excepthook = old_hook
        threading.excepthook = old_thread
        c.stop()


def test_never_raises_into_app():
    c = make_client()
    try:
        class Bad:
            def __str__(self):
                raise RuntimeError("no")

        c.log("log", [Bad(), object(), {1: Bad()}])
        c.network({"url": object()})
        c.set_route("push", "page", None, None)  # type: ignore[arg-type]
        c.identify(None)  # type: ignore[arg-type]
    finally:
        c.stop()
