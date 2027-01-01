"""Console values as atoms, with the last 5,000 expandable ones kept."""

from __future__ import annotations

import math
import threading
import traceback
from collections import OrderedDict
from typing import Any, Dict

from .protocol import random_id
from .redact import REDACTED, Scrubber

MAX_ATOMS = 5000
MAX_CHILDREN = 500
_MAX_SAFE = 2 ** 53 - 1


class AtomRegistry:
    def __init__(self, scrubber: Scrubber) -> None:
        self._scrubber = scrubber
        self._values: "OrderedDict[str, Any]" = OrderedDict()
        self._lock = threading.Lock()

    def _child(self, key: str, value: Any) -> Dict[str, Any]:
        return self.to_atom(REDACTED if value is not None and self._scrubber.is_secret(key) else value)

    def to_atom(self, value: Any) -> Dict[str, Any]:
        aid = random_id()
        if value is None:
            return {"id": aid, "type": "null", "value": None}
        if isinstance(value, bool):
            return {"id": aid, "type": "boolean", "value": value}
        if isinstance(value, int):
            if abs(value) > _MAX_SAFE:
                return {"id": aid, "type": "bigint", "value": "%dn" % value}
            return {"id": aid, "type": "number", "value": value}
        if isinstance(value, float):
            if math.isnan(value) or math.isinf(value):
                return {"id": aid, "type": "number", "value": "NaN" if math.isnan(value) else ("Infinity" if value > 0 else "-Infinity")}
            return {"id": aid, "type": "number", "value": value}
        if isinstance(value, str):
            return {"id": aid, "type": "string", "value": self._scrubber.text(value)}
        if isinstance(value, BaseException):
            try:
                text = "".join(traceback.format_exception(type(value), value, value.__traceback__)).rstrip()
            except Exception:
                text = "%s: %s" % (type(value).__name__, value)
            return {"id": aid, "type": "error", "value": self._scrubber.text(text)}
        if isinstance(value, (dict, list, tuple, set, frozenset)):
            atom_id = random_id()
            self._remember(atom_id, value)
            return {"id": aid, "type": "atom", "__atomId": atom_id, "value": self._preview(value)}
        if isinstance(value, (bytes, bytearray)):
            return {"id": aid, "type": "string", "value": "(binary, %d B)" % len(value)}
        try:
            text = str(value)
        except Exception:
            text = "<unprintable %s>" % type(value).__name__
        return {"id": aid, "type": "string", "value": self._scrubber.text(text)}

    def resolve_detail(self, atom_id: str) -> Dict[str, Any]:
        with self._lock:
            target = self._values.get(atom_id)
        if target is None:
            return {}
        result: Dict[str, Any] = {}
        if isinstance(target, dict):
            for i, (k, v) in enumerate(target.items()):
                if i >= MAX_CHILDREN:
                    break
                result[str(k)] = self._child(str(k), v)
            return result
        for i, item in enumerate(target):
            if i >= MAX_CHILDREN:
                break
            result[str(i)] = self.to_atom(item)
        return result

    def _remember(self, atom_id: str, value: Any) -> None:
        with self._lock:
            self._values[atom_id] = value
            while len(self._values) > MAX_ATOMS:
                self._values.popitem(last=False)

    def _scalar(self, value: Any) -> str:
        if value is None:
            return "None"
        if isinstance(value, str):
            import json

            return json.dumps(self._scrubber.text(value), ensure_ascii=False)
        if isinstance(value, (bool, int, float)):
            return str(value)
        if isinstance(value, (list, tuple, set, frozenset)):
            return "Array(%d)" % len(value)
        if isinstance(value, dict):
            return "{…}"
        try:
            return self._scrubber.text(str(value))
        except Exception:
            return "…"

    def _preview(self, value: Any) -> str:
        if isinstance(value, dict):
            items = list(value.items())[:5]
            sample = ", ".join(
                "%s: %s" % (k, REDACTED if v is not None and self._scrubber.is_secret(str(k)) else self._scalar(v))
                for k, v in items[:4]
            )
            return "{%s%s}" % (sample, ", …" if len(value) > 4 else "")
        seq = list(value)
        sample = ", ".join(self._scalar(i) for i in seq[:5])
        return "(%d) [%s%s]" % (len(seq), sample, ", …" if len(seq) > 5 else "")
