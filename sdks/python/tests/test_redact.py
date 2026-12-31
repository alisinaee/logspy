import json
from pathlib import Path

import pytest

from logspy.patterns import (
    DEFAULT_REDACT_PATTERNS,
    apply_patterns,
    build_key_set,
    hide_split_parts,
)
from logspy.redact import (
    DEFAULT_REDACTED_HEADERS,
    DEFAULT_REDACTED_KEYS,
    Scrubber,
    redact_body,
    redact_url,
)

VECTORS = Path(__file__).resolve().parents[3] / "packages" / "logspy" / "test" / "format"
NAMES = build_key_set(list(DEFAULT_REDACTED_KEYS) + list(DEFAULT_REDACTED_HEADERS))


def load(name):
    return json.loads((VECTORS / name).read_text(encoding="utf-8"))


@pytest.mark.parametrize("case", load("vectors.json"), ids=lambda c: c["in"][:40])
def test_shared_text_vectors(case):
    patterns = set(DEFAULT_REDACT_PATTERNS) | set(case.get("enable", []))
    assert apply_patterns(case["in"], patterns, NAMES) == case["out"]
    # Applying it again changes nothing.
    assert apply_patterns(case["out"], patterns, NAMES) == case["out"]


@pytest.mark.parametrize("case", load("vectors_parts.json"), ids=lambda c: json.dumps(c["in"])[:40])
def test_shared_log_call_vectors(case):
    patterns = set(DEFAULT_REDACT_PATTERNS)
    hidden = [
        apply_patterns(p, patterns, NAMES) if isinstance(p, str) else p
        for p in hide_split_parts(case["in"], patterns, NAMES)
    ]
    assert hidden == case["out"]


def test_scrubber_parts_and_text():
    s = Scrubber()
    assert s.parts(["token:", "abc123xyz"]) == ["token:", "<redacted>"]
    assert s.text("password=hunter2 ok") == "password=<redacted> ok"
    assert s.text('{"password":"x","a":1}') == '{"password":"<redacted>","a":1}'


def test_bodies():
    k = build_key_set(DEFAULT_REDACTED_KEYS)
    assert redact_body('{"a":[{"Password":"s1","n":{"TOKEN":12}}]}', k) == (
        '{"a":[{"Password":"<redacted>","n":{"TOKEN":"<redacted>"}}]}'
    )
    assert redact_body('{"password":"hunter2', k) == '{"password":"<redacted>"'
    assert redact_body('42["auth",{"token":"hunter2"}]', k) == '42["auth",{"token":"<redacted>"}]'
    assert redact_body("user=a&password=hunter2", k) == "user=a&password=<redacted>"
    multipart = (
        '--b\r\ncontent-disposition: form-data; name="password"\r\n\r\nhunter2\r\n--b\r\n'
        'content-disposition: form-data; name="a"\r\n\r\n1\r\n--b--'
    )
    out = redact_body(multipart, k, "multipart/form-data; boundary=b")
    assert "hunter2" not in out and "\r\n1\r\n" in out
    assert redact_body("plain text password=1", k) == "plain text password=1"


def test_urls_and_headers():
    assert redact_url("https://bob:pw@h.test/x?token=abc&page=1") == "https://bob:%3Credacted%3E@h.test/x?token=%3Credacted%3E&page=1"
    assert redact_url("/x?a=1#access_token=zzz") == "/x?a=1#access_token=%3Credacted%3E"
    s = Scrubber()
    assert s.url("http://h.test/p?api_key=1&q=2") == "http://h.test/p?api_key=%3Credacted%3E&q=2"
    headers = s.headers([("Authorization", "Bearer abcdef123456"), ("X-LogSpy-Key", "k"), ("Accept", "*/*")])
    assert headers == [("Authorization", "<redacted>"), ("X-LogSpy-Key", "<redacted>"), ("Accept", "*/*")]


def test_value_hides_secret_keys_at_any_depth():
    s = Scrubber()
    assert s.value({"user": {"password": "x", "n": 1}, "l": [("token", "t"), ("a", "b")]}) == {
        "user": {"password": "<redacted>", "n": 1},
        "l": [["token", "<redacted>"], ["a", "b"]],
    }
