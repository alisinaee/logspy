"""Hides secrets in the recorded copy of texts, bodies, URLs and headers. A port
of ``packages/logspy/lib/src/rules``. Nothing here touches what the app sends or
receives."""

from __future__ import annotations

import re
from typing import Any, Callable, Iterable, List, Optional, Sequence, Set, Tuple
from urllib.parse import unquote

from .patterns import (
    DEFAULT_REDACT_PATTERNS,
    REDACTED,
    REDACTED_IN_URL,
    apply_patterns,
    build_key_set,
    hide_split_parts,
    is_secret_name,
    normalize_key,
)

IN_URL = REDACTED_IN_URL

DEFAULT_REDACTED_HEADERS = (
    "authorization",
    "proxy-authorization",
    "cookie",
    "set-cookie",
    "x-api-key",
    "x-auth-token",
    "x-access-token",
    "x-csrf-token",
    "x-xsrf-token",
    "x-session-token",
    "x-session-id",
    "x-logspy-key",
)

DEFAULT_REDACTED_KEYS = (
    "password", "passwd", "pwd", "new_password", "old_password", "current_password",
    "confirm_password", "secret", "client_secret", "client_assertion", "private_key",
    "authorization", "cookie", "set_cookie", "jwt", "bearer_token", "access_token",
    "refresh_token", "id_token", "auth_token", "session_id", "session_token",
    "csrf_token", "xsrf_token", "token", "api_key", "apikey", "otp", "pin", "cvv", "cvv2",
)


def _decode(text: str) -> str:
    try:
        return unquote(text.replace("+", " "), errors="strict")
    except Exception:
        return text


class Scrubber:
    """Every rule of one config: first the secret names, then the text patterns.
    When a step fails, the whole value becomes ``<redacted>``."""

    def __init__(
        self,
        redact_headers: Optional[Iterable[str]] = None,
        redact_body_keys: Optional[Iterable[str]] = None,
        redact_query_params: Optional[Iterable[str]] = None,
        redact_patterns: Optional[Iterable[str]] = None,
    ) -> None:
        headers = list(DEFAULT_REDACTED_HEADERS if redact_headers is None else redact_headers)
        keys = list(DEFAULT_REDACTED_KEYS if redact_body_keys is None else redact_body_keys)
        params = list(DEFAULT_REDACTED_KEYS if redact_query_params is None else redact_query_params)
        self._headers = {h.lower() for h in headers}
        self._keys = build_key_set(keys)
        self._params = build_key_set(params)
        self._names = build_key_set(keys + params + headers)
        self._patterns = set(DEFAULT_REDACT_PATTERNS if redact_patterns is None else redact_patterns)

    def extend(self, headers: Iterable[str] = (), keys: Iterable[str] = ()) -> None:
        """Adds names from the server's privacy settings."""
        headers = list(headers)
        keys = list(keys)
        self._headers |= {h.lower() for h in headers}
        self._keys |= build_key_set(keys)
        self._params |= build_key_set(keys)
        self._names |= build_key_set(headers + keys)

    def is_secret(self, name: str) -> bool:
        """Whether the value of ``name`` in an object or a store is secret."""
        return is_secret_name(name, self._keys)

    def text(self, value: str) -> str:
        """A text that is not a body: a log line, an error, a route."""
        try:
            out = redact_urls_in_text(value, self._params)
            if re.match(r"\s*[{\[]", out):
                out = redact_body(out, self._keys)
            return apply_patterns(out, self._patterns, self._names)
        except Exception:
            return REDACTED

    def parts(self, values: Sequence[Any]) -> List[Any]:
        """The parts of one log call, with what a secret name before them hides."""
        try:
            return hide_split_parts(values, self._patterns, self._names)
        except Exception:
            return [REDACTED]

    def pattern(self, value: str) -> str:
        return apply_patterns(value, self._patterns, self._names)

    def body(self, value: str, content_type: str = "") -> str:
        """A request or response body."""
        try:
            return self.pattern(redact_body(value, self._keys, content_type))
        except Exception:
            return REDACTED

    def url(self, value: str) -> str:
        """A URL, absolute or relative."""
        try:
            out = redact_url_parts(value, self._params)
            m = re.search(r"[?#]", out)
            if m:
                cut = m.start()

                def repl(mm: "re.Match[str]") -> str:
                    plain = _decode(mm.group(1))
                    if plain != REDACTED and self.pattern(plain) != plain:
                        return "=" + IN_URL
                    return mm.group(0)

                out = out[:cut] + re.sub(r"=([^&#]+)", repl, out[cut:])
            return self.pattern(out).replace(REDACTED, IN_URL)
        except Exception:
            return REDACTED

    def headers(self, values: Iterable[Tuple[str, str]]) -> List[Tuple[str, str]]:
        out: List[Tuple[str, str]] = []
        for name, value in values:
            try:
                if name.lower() in self._headers or (value != "" and self.is_secret(name)):
                    out.append((name, REDACTED))
                else:
                    out.append((name, self.pattern(redact_urls_in_text(value, self._params))))
            except Exception:
                out.append((name, REDACTED))
        return out

    def value(self, value: Any, depth: int = 0) -> Any:
        """A copy of ``value`` with secret names and texts hidden, at any depth."""
        if isinstance(value, str):
            return self.text(value)
        if value is None or isinstance(value, (bool, int, float)):
            return value
        if depth > 20:
            return "…"
        if isinstance(value, dict):
            return {
                str(k): REDACTED if v is not None and self.is_secret(str(k)) else self.value(v, depth + 1)
                for k, v in value.items()
            }
        if isinstance(value, (list, tuple, set, frozenset)):
            out = []
            for item in value:
                # A `[name, value]` pair of a form.
                if isinstance(item, (list, tuple)) and len(item) == 2 and isinstance(item[0], str):
                    out.append([item[0], REDACTED if self.is_secret(item[0]) else self.value(item[1], depth + 1)])
                else:
                    out.append(self.value(item, depth + 1))
            return out
        return self.text(str(value))


def redact_headers(
    headers: Iterable[Tuple[str, str]], blocked: Iterable[str] = DEFAULT_REDACTED_HEADERS
) -> List[Tuple[str, str]]:
    lower = {h.lower() for h in blocked}
    return [(n, REDACTED if n.lower() in lower else v) for n, v in headers]


def redact_url(raw_url: str, redacted_params: Iterable[str] = DEFAULT_REDACTED_KEYS) -> str:
    """A URL, absolute or relative, without its password and secret parameters."""
    return redact_url_parts(raw_url, build_key_set(redacted_params))


_URL_USER = re.compile(r"^([a-z][a-z0-9+.-]*:)?//([^/?#]*)@", re.I)


def redact_url_parts(url: str, names: Set[str]) -> str:
    def user_repl(m: "re.Match[str]") -> str:
        user = m.group(2)
        colon = user.find(":")
        if colon < 0:
            return m.group(0)
        return "%s//%s:%s@" % (m.group(1) or "", user[:colon], IN_URL)

    # The last `@` before the path, as browsers read it.
    out = _URL_USER.sub(user_repl, url)
    m = re.search(r"[?#]", out)
    if not m:
        return out
    cut = m.start()

    def pair_repl(mm: "re.Match[str]") -> str:
        if normalize_key(_decode(mm.group(2))) in names:
            return "%s%s=%s" % (mm.group(1), mm.group(2), IN_URL)
        return mm.group(0)

    return out[:cut] + re.sub(r"([?#&])([^?#&=]+)=([^&#]+)", pair_repl, out[cut:])


_QUOTED_USERINFO = re.compile(r"(https?|wss?)://([^:/?#\s@]+):[^/?#\s@]+@", re.I)
_QUOTED_PAIR = re.compile(r"([?&#;]([^=?&#;\s'\"<>,)]+)=)[^&#;\s'\"<>,)]+")


def redact_urls_in_text(text: str, names: Set[str]) -> str:
    """``text`` with the secrets of the URLs quoted in it hidden."""
    out = text
    if "://" in out and "@" in out:
        out = _QUOTED_USERINFO.sub(lambda m: "%s://%s:%s@" % (m.group(1), m.group(2), REDACTED), out)
    if "=" not in out:
        return out

    def repl(m: "re.Match[str]") -> str:
        return m.group(1) + REDACTED if normalize_key(_decode(m.group(2))) in names else m.group(0)

    return _QUOTED_PAIR.sub(repl, out)


_JSON_START = re.compile(r"\ufeff?\s*(?:\d+(?:/[^,\[{]*,)?\d*)?[\[{]")
_PAIR_START = re.compile(r"[^=&\s<>{}\[\]\"]*(?:\[[^\]=&\s]*\])*=")


def redact_body(body: str, names: Set[str], content_type: str = "") -> str:
    """``body`` with the values of secret names replaced. Only JSON, form and
    multipart text is changed; everything else stays as it is."""
    if not body or not names or body.startswith("data:"):
        return body
    ctype = content_type.lower()
    if ctype.startswith("multipart/"):
        return _redact_multipart(body, names) if body.startswith("--") else _redact_lines(body, names, False)
    # The text's own shape goes before the label. JSON may stand behind a
    # socket.io packet number, as in `42["auth",{…}]`.
    if _JSON_START.match(body):
        return _redact_json_text(body, names)
    if _PAIR_START.match(body):
        return _redact_lines(body, names, True) if "\n" in body else _redact_pairs(body, names)
    if "json" in ctype:
        return _redact_json_text(body, names)
    if "urlencoded" in ctype:
        return _redact_pairs(body, names)
    return body


def _redact_pairs(text: str, names: Set[str]) -> str:
    out = []
    for pair in text.split("&"):
        eq = pair.find("=")
        if eq < 0 or eq == len(pair) - 1:
            out.append(pair)
        elif normalize_key(_decode(pair[:eq])) in names:
            out.append(pair[:eq + 1] + REDACTED)
        else:
            out.append(pair)
    return "&".join(out)


_LINE_NAME = re.compile(r"([^=\r\n]{1,128})=")


def _redact_lines(text: str, names: Set[str], pairs: bool) -> str:
    out: List[str] = []
    hiding = False
    for line in text.split("\n"):
        m = _LINE_NAME.match(line)
        if m:
            # A file line names the file, not its content.
            hiding = normalize_key(m.group(1)) in names and not line.startswith("@", m.end())
            if hiding:
                out.append(m.group(0) + REDACTED)
                continue
        elif hiding:
            continue
        kept = _redact_pairs(line, names) if pairs else line
        # The value may go on in the next line.
        if kept != line:
            hiding = kept.endswith(REDACTED)
        out.append(kept)
    return "\n".join(out)


_MULTIPART = re.compile(
    r'((?:^|\r?\n)content-disposition:(?![^\r\n]*\bfilename=)[^\r\n]*\bname="([^"]*)"[^\r\n]*\r?\n'
    r"(?:[^\r\n]+\r?\n)*\r?\n)([\s\S]*?)(?=\r?\n--|\Z)",
    re.I,
)


def _redact_multipart(text: str, names: Set[str]) -> str:
    def repl(m: "re.Match[str]") -> str:
        return m.group(1) + REDACTED if normalize_key(m.group(2)) in names else m.group(0)

    return _MULTIPART.sub(repl, text)


def _skip_space(s: str, frm: int) -> int:
    i = frm
    while i < len(s) and s[i] in " \t\n\r":
        i += 1
    return i


def _string_end(s: str, start: int) -> int:
    i = start + 1
    while i < len(s):
        if s[i] == "\\":
            i += 1
        elif s[i] == '"':
            return i + 1
        i += 1
    return len(s)


def _value_end(s: str, start: int) -> int:
    if s[start] == '"':
        return _string_end(s, start)
    i = start
    if s[start] in "{[":
        depth = 0
        while i < len(s):
            c = s[i]
            if c == '"':
                i = _string_end(s, i)
                continue
            if c in "{[":
                depth += 1
            if c in "}]":
                depth -= 1
                if depth == 0:
                    return i + 1
            i += 1
        return len(s)
    while i < len(s) and s[i] not in " \t\n\r,}]":
        i += 1
    return i


def _redact_json_text(s: str, names: Set[str]) -> str:
    """Splices the text instead of parsing it, so key order, numbers and spacing
    survive, and cut-off JSON is still covered."""
    import json

    out: List[str] = []
    copied = 0
    i = 0
    while i < len(s):
        i = s.find('"', i)
        if i < 0:
            break
        end = _string_end(s, i)
        colon = _skip_space(s, end)
        if colon >= len(s) or s[colon] != ":":
            i = end
            continue
        key = s[i + 1:end - 1]
        if "\\" in key:
            try:
                key = json.loads(s[i:end])
            except Exception:
                pass
        value = _skip_space(s, colon + 1)
        stop = _value_end(s, value) if normalize_key(key) in names and value < len(s) else value
        if stop == value:
            i = colon + 1
            continue
        out.append('%s"%s"' % (s[copied:value], REDACTED))
        copied = stop
        i = stop
    return s if copied == 0 else "".join(out) + s[copied:]
