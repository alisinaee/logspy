"""Configuration. The SDK is off unless ``enabled`` is true and ``server`` is set."""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Iterable, Optional, Tuple

from .patterns import DEFAULT_REDACT_PATTERNS
from .redact import DEFAULT_REDACTED_HEADERS, DEFAULT_REDACTED_KEYS

DEFAULT_MAX_BODY_BYTES = 2 * 1024 * 1024


@dataclass
class LogSpyConfig:
    enabled: bool = False
    server: str = ""
    project: str = "default"
    ssl: Optional[bool] = None
    secret: Optional[str] = None
    ingest_key: Optional[str] = None
    title: Optional[str] = None
    #: ``"always"`` or ``"on-demand"`` (capture starts paused).
    tracking: str = "always"
    remote_control: bool = True
    redact_headers: Tuple[str, ...] = field(default_factory=lambda: DEFAULT_REDACTED_HEADERS)
    redact_body_keys: Tuple[str, ...] = field(default_factory=lambda: DEFAULT_REDACTED_KEYS)
    redact_query_params: Tuple[str, ...] = field(default_factory=lambda: DEFAULT_REDACTED_KEYS)
    #: Kinds of secrets found by their shape in any text.
    redact_patterns: frozenset = DEFAULT_REDACT_PATTERNS
    max_body_bytes: int = DEFAULT_MAX_BODY_BYTES
    #: Fetch ``GET /api/v1/settings`` on connect (best effort).
    fetch_remote_settings: bool = True

    @property
    def is_active(self) -> bool:
        return bool(self.enabled and self.server and self.server.strip())
