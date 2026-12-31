"""LOGSPY remote logger SDK for Python (Wire Protocol v1)."""

from .capture import LogSpyHandler, install_excepthooks, install_logging
from .client import LogSpyClient
from .config import LogSpyConfig
from .core import (
    get_client,
    identify,
    is_enabled,
    log,
    pause,
    resume,
    route,
    set_storage_provider,
    start,
    stop,
)
from .network import install_network, uninstall_network
from .protocol import SDK_ID
from .redact import Scrubber
from .version import LOGSPY_PY_VERSION

__version__ = LOGSPY_PY_VERSION

__all__ = [
    "LOGSPY_PY_VERSION",
    "LogSpyClient",
    "LogSpyConfig",
    "LogSpyHandler",
    "SDK_ID",
    "Scrubber",
    "get_client",
    "identify",
    "install_excepthooks",
    "install_logging",
    "install_network",
    "is_enabled",
    "log",
    "pause",
    "resume",
    "route",
    "set_storage_provider",
    "start",
    "stop",
    "uninstall_network",
]
