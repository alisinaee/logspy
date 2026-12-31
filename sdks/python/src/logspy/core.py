"""The module-level API: one shared client."""

from __future__ import annotations

import logging
from typing import Any, Callable, Dict, List, Optional

from . import capture, network
from .client import LogSpyClient
from .config import LogSpyConfig

_client: Optional[LogSpyClient] = None


def get_client() -> Optional[LogSpyClient]:
    return _client


def is_enabled() -> bool:
    c = _client
    return bool(c and c.is_enabled and c.is_running)


def start(
    config: LogSpyConfig,
    capture_logging: bool = True,
    capture_errors: bool = True,
    capture_network: bool = True,
) -> Optional[LogSpyClient]:
    """Starts LOGSPY. With ``enabled=False`` or an empty ``server`` nothing is
    installed, no thread or socket is opened and no buffer is allocated."""
    global _client
    try:
        if not config.is_active:
            return None
        if _client is not None:
            stop()
        client = LogSpyClient(config)
        client.start()
        _client = client
        if capture_logging:
            capture.install_logging(client)
        if capture_errors:
            capture.install_excepthooks(client)
        if capture_network:
            network.install_network(client)
        return client
    except Exception:
        return None


def stop() -> None:
    global _client
    try:
        capture.uninstall()
        network.uninstall_network()
        if _client is not None:
            _client.stop()
    except Exception:
        pass
    _client = None


def pause() -> None:
    if _client:
        _client.pause()


def resume() -> None:
    if _client:
        _client.resume()


def identify(user: str, traits: Optional[Dict[str, str]] = None) -> None:
    if _client:
        _client.identify(user, traits)


def log(*args: Any, level: str = "log") -> None:
    if _client:
        _client.log(level, list(args))


def route(operation: str, name: str, address: str = "", kind: str = "page") -> None:
    if _client:
        _client.set_route(operation, kind, name, address)


def set_storage_provider(provider: Optional[Callable[[], Dict[str, Any]]]) -> None:
    if _client:
        _client.set_storage_provider(provider)
