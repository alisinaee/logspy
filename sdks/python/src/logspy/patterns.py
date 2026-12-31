"""Secrets found by their shape in any text: tokens, ``name=value`` pairs, card
numbers. A port of ``packages/logspy/lib/src/rules/patterns.dart``; both are
tested with ``packages/logspy/test/format/vectors.json``."""

from __future__ import annotations

import re
from typing import Any, Iterable, List, Optional, Sequence, Set, Tuple

REDACTED = "<redacted>"
REDACTED_IN_URL = "%3Credacted%3E"

JWT = "jwt"
AUTH_SCHEME = "auth_scheme"
NAMED_VALUE = "named_value"
URL_USERINFO = "url_userinfo"
CARD = "card"
PHONE = "phone"
IRAN_NATIONAL_ID = "iran_national_id"

#: What is hidden unless the app says otherwise.
DEFAULT_REDACT_PATTERNS = frozenset({JWT, AUTH_SCHEME, NAMED_VALUE, URL_USERINFO, CARD})


def normalize_key(key: str) -> str:
    """Case, ``_`` and ``-`` do not count: ``access_token`` is also ``accessToken``."""
    return key.lower().replace("_", "").replace("-", "")


def build_key_set(keys: Iterable[str]) -> Set[str]:
    return {normalize_key(k) for k in keys}


def is_secret_name(name: str, names: Set[str]) -> bool:
    """Also ``auth.token``: the last part of a dotted name counts."""
    if normalize_key(name) in names:
        return True
    dot = name.rfind(".")
    return dot >= 0 and normalize_key(name[dot + 1:]) in names


_DATA_URL = re.compile(r"data:[\w/+.-]{0,100};base64,[A-Za-z0-9+/=]*")


def apply_patterns(text: str, patterns: Set[str], names: Set[str]) -> str:
    """``text`` with what ``patterns`` find replaced. A ``data:`` URL stays."""
    if not text or not patterns or text.startswith("data:"):
        return text
    if ";base64," not in text:
        return _apply_all(text, patterns, names)
    out = []
    start = 0
    for m in _DATA_URL.finditer(text):
        out.append(_apply_all(text[start:m.start()], patterns, names))
        out.append(m.group(0))
        start = m.end()
    out.append(_apply_all(text[start:], patterns, names))
    return "".join(out)


_USERINFO = re.compile(r"://([^:/?#\s@\"'<>]*):[^/?#\s\"']*@")


def _apply_all(text: str, patterns: Set[str], names: Set[str]) -> str:
    out = text
    if JWT in patterns:
        out = _hide_jwt(out)
    if AUTH_SCHEME in patterns:
        out = _hide_auth_scheme(out)
    if NAMED_VALUE in patterns:
        out = _hide_named_values(out, names)
    if URL_USERINFO in patterns and "://" in out:
        out = _USERINFO.sub(lambda m: "://%s:%s@" % (m.group(1), REDACTED), out)
    return _hide_numbers(out, patterns)


def hide_split_parts(parts: Sequence[Any], patterns: Set[str], names: Set[str]) -> List[Any]:
    """The parts of one log call with the value after a secret name replaced, as
    in ``log("token:", token)``. Nothing, ``True``, ``False`` and ``''`` stay."""
    if len(parts) < 2 or NAMED_VALUE not in patterns:
        return list(parts)
    formatted = _format_hides(parts, names)
    out = []
    for i, part in enumerate(parts):
        if i > 0 and not _says_nothing(part) and (i in formatted or _names_next(parts[i - 1], names)):
            out.append(REDACTED)
        else:
            out.append(part)
    return out


def _says_nothing(value: Any) -> bool:
    return value is None or isinstance(value, bool) or value == ""


_FORMAT_PLACE = re.compile(r"%(?:%|[sdifoOc])")


def _format_hides(parts: Sequence[Any], names: Set[str]) -> Set[int]:
    hidden: Set[int] = set()
    fmt = parts[0]
    if not isinstance(fmt, str) or "%" not in fmt:
        return hidden
    nxt = 1
    for m in _FORMAT_PLACE.finditer(fmt):
        if m.group(0) == "%%":
            continue
        before = re.sub(r"[\"'\\]+$", "", fmt[:m.start()])
        if re.search(r"[:=]\s*$", before) and _names_next(before, names):
            hidden.add(nxt)
        nxt += 1
    return hidden


def _names_next(part: Any, names: Set[str]) -> bool:
    """``token``, ``my password =``, ``got accessToken: ``."""
    if not isinstance(part, str):
        return False
    text = part.strip()
    end = len(text)
    if end == 0:
        return False
    last = text[end - 1]
    separated = last in (":", "=")
    if separated:
        end = _name_end(text, end - 1)
    start = end
    while start > 0 and end - start <= 128 and _is_name_char(text[start - 1]):
        start -= 1
    if start == end:
        return False
    # Without a `:` or `=`, only the name on its own: not `refresh the token`.
    if not separated and start > 0:
        return False
    return is_secret_name(text[start:end], names)


def _is_blank(c: str) -> bool:
    return c == " " or c == "\t"


def _is_digit(c: str) -> bool:
    return "0" <= c <= "9"


def _is_letter(c: str) -> bool:
    return ("a" <= c <= "z") or ("A" <= c <= "Z")


def _is_alnum(c: str) -> bool:
    return _is_digit(c) or _is_letter(c)


def _is_token(c: str) -> bool:
    """A base64url character."""
    return _is_alnum(c) or c == "_" or c == "-"


def _is_name_char(c: str) -> bool:
    return _is_token(c) or c == "."


def _name_end(s: str, separator: int) -> int:
    """Where the name before the separator ends: before blanks and the quote of
    ``"name":`` or ``\\"name\\":``."""
    j = separator - 1
    while j >= 0 and _is_blank(s[j]):
        j -= 1
    if j >= 0 and s[j] in ('"', "'"):
        j -= 1
        while j >= 0 and s[j] == "\\":
            j -= 1
    return j + 1


class _Edit:
    """Splices replacements into a text."""

    def __init__(self, text: str) -> None:
        self.text = text
        self._out: List[str] = []
        self._copied = 0
        self.edited = False

    def replace(self, start: int, end: int) -> None:
        self._out.append(self.text[self._copied:start])
        self._out.append(REDACTED)
        self._copied = end
        self.edited = True

    @property
    def result(self) -> str:
        if not self.edited:
            return self.text
        return "".join(self._out) + self.text[self._copied:]


def _token_end(s: str, start: int) -> int:
    i = start
    n = len(s)
    while i < n and _is_token(s[i]):
        i += 1
    return i


def _hide_jwt(s: str) -> str:
    if "eyJ" not in s:
        return s
    edit = _Edit(s)
    frm = 0
    while True:
        start = s.find("eyJ", frm)
        if start < 0:
            break
        frm = _token_end(s, start)
        if not s.startswith(".eyJ", frm):
            continue
        end = _token_end(s, frm + 1)
        more = 0
        # The signature, which may be empty, or the other parts of a JWE.
        while more < 3 and end < len(s) and s[end] == ".":
            end = _token_end(s, end + 1)
            more += 1
        if more == 0:
            continue
        edit.replace(start, end)
        frm = end
    return edit.result


_SCHEME = re.compile(r"(bearer|basic)( +)([A-Za-z0-9._~+/=-]+)", re.I)
_SCHEME_SECRET_CHARS = re.compile(r"[0-9._~+/=-]")


def _hide_auth_scheme(s: str) -> str:
    def repl(m: "re.Match[str]") -> str:
        scheme, space, found = m.group(1), m.group(2), m.group(3)
        # A full stop ends the sentence, not the credential.
        value = found.rstrip(".")
        if len(value) < 8:
            return m.group(0)
        rest = value[1:]
        # Prose such as `Bearer authentication failed` stays.
        secret = bool(_SCHEME_SECRET_CHARS.search(value)) or (
            re.search(r"[A-Z]", rest) is not None and re.search(r"[a-z]", rest) is not None
        )
        if not secret:
            return m.group(0)
        return "%s%s%s%s" % (scheme, space, REDACTED, found[len(value):])

    return _SCHEME.sub(repl, s)


def _ends_bare(c: str) -> bool:
    """What ends a value without quotes: space, ``,`` ``;`` ``&`` ``}`` ``]`` ``)``."""
    return c == " " or "\t" <= c <= "\r" or c in ",;&}])"


#: Their value is the whole line.
_WHOLE_LINE = {"authorization", "proxyauthorization", "cookie", "setcookie"}
_KEPT = re.compile(r"^(?:null|true|false|%[sdifoOc])$")
_FORMAT_ARG = re.compile(r"^%[sdifoOc]$")


def _hide_named_values(s: str, names: Set[str]) -> str:
    edit = _Edit(s)
    length = len(s)
    i = -1
    while i + 1 < length:
        i += 1
        separator = s[i]
        if separator != ":" and separator != "=":
            continue
        # The scheme of a URL.
        if separator == ":" and s.startswith("//", i + 1):
            continue

        # The name, backwards: `name=`, `name :`, `"name":`, `\"name\":`.
        name_stop = _name_end(s, i)
        j = name_stop - 1
        while j >= 0 and name_stop - j <= 128 and _is_name_char(s[j]):
            j -= 1
        name_start = j + 1
        if name_start == name_stop:
            continue
        name = s[name_start:name_stop]
        if not is_secret_name(name, names):
            continue
        name = name[name.rfind(".") + 1:]

        start = i + 1
        while start < length and _is_blank(s[start]):
            start += 1
        quote = start
        while quote < length and s[quote] == "\\":
            quote += 1
        mark = s[quote] if quote < length else ""
        if mark == '"' or mark == "'":
            frm = quote + 1
            end = _closing_quote(s, frm, mark, quote - start)
            if (
                end > frm
                and not s.startswith(REDACTED, frm)
                and not _FORMAT_ARG.match(s[frm:min(end, frm + 3)])
            ):
                edit.replace(frm, end)
                i = end - 1
            continue
        if start >= length:
            continue
        if s.startswith(REDACTED, start) or s.startswith(REDACTED_IN_URL, start):
            continue

        first = s[start]
        end = start
        # `?cookie=a&page=1` is a query, where the value ends at the `&`.
        before = s[name_start - 1] if name_start > 0 else ""
        in_query = separator == "=" and before in ("?", "&")
        if first == "{" or first == "[":
            end = _block_end(s, start)
            # Nothing in it.
            if end - start <= 2:
                continue
        elif not in_query and normalize_key(name) in _WHOLE_LINE:
            while end < length and s[end] != "\n" and s[end] != "\r":
                end += 1
            while end > start and _is_blank(s[end - 1]):
                end -= 1
        else:
            while end < length and not _ends_bare(s[end]):
                end += 1
        if end == start:
            continue
        if end - start <= 5 and _KEPT.match(s[start:end]):
            continue
        edit.replace(start, end)
        i = end - 1
    return edit.result


def _closing_quote(s: str, frm: int, quote: str, escapes: int) -> int:
    """Where the quoted value that starts at ``frm`` ends. With ``escapes``
    backslashes before its quote, as in JSON inside a string, it ends at a quote
    with that many; a quote inside the value has more."""
    slashes = 0
    for i in range(frm, len(s)):
        c = s[i]
        if c == "\\":
            slashes += 1
            continue
        if c == quote and slashes % (2 * escapes + 2) == escapes:
            return i - escapes
        slashes = 0
    return len(s)


def _block_end(s: str, start: int) -> int:
    """The index after the ``{…}`` or ``[…]`` that opens at ``start``."""
    depth = 0
    i = start
    n = len(s)
    while i < n:
        c = s[i]
        if c == '"':
            i = _closing_quote(s, i + 1, '"', 0)
        elif c in "{[":
            depth += 1
        elif c in "}]":
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    return n


def _hide_numbers(s: str, patterns: Set[str]) -> str:
    card = CARD in patterns
    phone = PHONE in patterns
    national = IRAN_NATIONAL_ID in patterns
    if not (card or phone or national):
        return s
    edit = _Edit(s)
    length = len(s)

    def letter_before(start: int) -> bool:
        if start == 0:
            return False
        c = s[start - 1]
        return _is_letter(c) or c == "."

    def letter_after(end: int) -> bool:
        # A full stop at the end of a sentence is not a decimal point.
        if end >= length:
            return False
        c = s[end]
        return _is_letter(c) or (c == "." and end + 1 < length and _is_alnum(s[end + 1]))

    i = 0
    while i < length:
        if not _is_digit(s[i]):
            i += 1
            continue
        # Digits with single spaces or dashes between them, as groups.
        start = i
        groups: List[Tuple[int, int]] = []
        digits = 0
        group = i
        while True:
            while i < length and _is_digit(s[i]):
                i += 1
            groups.append((group, i))
            digits += i - group
            if i + 1 < length and s[i] in (" ", "-") and _is_digit(s[i + 1]):
                i += 1
                group = i
                continue
            break
        if digits < 9:
            continue
        end = i
        glued = letter_before(start) or letter_after(end)
        if card and not glued and _is_card(s, start, end, digits):
            edit.replace(start, end)
            continue
        if phone and not letter_after(end):
            if start > 0 and s[start - 1] == "+" and digits <= 15:
                edit.replace(start - 1, end)
                continue
            if not glued and digits == 11 and s.startswith("09", start):
                edit.replace(start, end)
                continue
        # One group on its own, next to other numbers.
        for frm, to in groups:
            if letter_before(frm) or letter_after(to):
                continue
            size = to - frm
            if (
                (card and len(groups) > 1 and _is_card(s, frm, to, size))
                or (phone and size == 11 and s.startswith("09", frm))
                or (national and size == 10 and _is_national_id(s, frm))
            ):
                edit.replace(frm, to)
    return edit.result


def _is_card(s: str, start: int, end: int, digits: int) -> bool:
    """13 to 19 digits that start with 2 to 6 and pass the Luhn sum."""
    if digits < 13 or digits > 19:
        return False
    if not ("2" <= s[start] <= "6"):
        return False
    total = 0
    odd = False
    for i in range(end - 1, start - 1, -1):
        c = s[i]
        if not _is_digit(c):
            continue
        d = ord(c) - 0x30
        if odd:
            d = d * 2 - 9 if d * 2 > 9 else d * 2
        total += d
        odd = not odd
    return total % 10 == 0


def _is_national_id(s: str, start: int) -> bool:
    digits = [ord(c) - 0x30 for c in s[start:start + 10]]
    if len(set(digits)) == 1:
        return False
    rest = sum(digits[i] * (10 - i) for i in range(9)) % 11
    return digits[9] == (rest if rest < 2 else 11 - rest)
