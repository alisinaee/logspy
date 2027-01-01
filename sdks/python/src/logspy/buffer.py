"""History buffer: the last broadcast messages, replayed on ``debugger-online``."""

from __future__ import annotations

import json
import threading
from collections import deque
from typing import Any, Deque, Dict, List, Optional, Tuple

MAX_ITEMS = 5000
MAX_BYTES = 24 * 1024 * 1024


class RingBuffer:
    """Keeps up to ``max_items`` messages and about ``max_bytes`` of their text."""

    def __init__(self, max_items: int = MAX_ITEMS, max_bytes: int = MAX_BYTES) -> None:
        self.max_items = max(0, max_items)
        self.max_bytes = max(0, max_bytes)
        self._items: Deque[Tuple[str, Dict[str, Any], int]] = deque()
        self._bytes = 0
        self._lock = threading.Lock()

    def __len__(self) -> int:
        return len(self._items)

    @property
    def size_bytes(self) -> int:
        return self._bytes

    def push(self, message: Dict[str, Any]) -> None:
        if self.max_items == 0:
            return
        data = message.get("data")
        raw_id = data.get("id") if isinstance(data, dict) else None
        mid = raw_id if isinstance(raw_id, str) else ""
        try:
            size = len(json.dumps(message, default=str))
        except Exception:
            size = 0
        with self._lock:
            self._items.append((mid, message, size))
            self._bytes += size
            while self._items and (len(self._items) > self.max_items or self._bytes > self.max_bytes):
                _, _, old = self._items.popleft()
                self._bytes -= old

    def since(self, latest_id: Optional[str] = None) -> List[Dict[str, Any]]:
        """Everything after ``latest_id``; all of it when empty or unknown."""
        with self._lock:
            items = list(self._items)
        if latest_id:
            for index, (mid, _, _) in enumerate(items):
                if mid == latest_id:
                    return [m for _, m, _ in items[index + 1:]]
        return [m for _, m, _ in items]

    def clear(self) -> None:
        with self._lock:
            self._items.clear()
            self._bytes = 0
