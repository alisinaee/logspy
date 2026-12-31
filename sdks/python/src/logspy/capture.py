"""Console capture: a ``logging.Handler`` and the uncaught-exception hooks."""

from __future__ import annotations

import logging
import sys
import threading
from typing import Any, Callable, List, Optional

from .client import LogSpyClient, in_logspy

_LEVELS = {
    logging.DEBUG: "debug",
    logging.INFO: "info",
    logging.WARNING: "warn",
    logging.ERROR: "error",
    logging.CRITICAL: "error",
}


def _level_name(levelno: int) -> str:
    if levelno >= logging.ERROR:
        return "error"
    if levelno >= logging.WARNING:
        return "warn"
    if levelno >= logging.INFO:
        return "info"
    return "debug"


class LogSpyHandler(logging.Handler):
    """Sends ``logging`` records to LOGSPY. Never raises into the app."""

    def __init__(self, client: LogSpyClient, level: int = logging.NOTSET) -> None:
        super().__init__(level)
        self._client = client

    def emit(self, record: logging.LogRecord) -> None:
        try:
            if in_logspy():
                return
            parts: List[Any] = [record.getMessage()]
            if record.exc_info and record.exc_info[1] is not None:
                parts.append(record.exc_info[1])
            self._client.log(_level_name(record.levelno), parts)
        except Exception:
            pass

    def handleError(self, record: logging.LogRecord) -> None:  # never print or raise
        pass


class _Hooks:
    def __init__(self) -> None:
        self.handler: Optional[LogSpyHandler] = None
        self.logger: Optional[logging.Logger] = None
        self.prev_excepthook: Optional[Callable[..., Any]] = None
        self.our_excepthook: Optional[Callable[..., Any]] = None
        self.prev_thread_hook: Optional[Callable[..., Any]] = None
        self.our_thread_hook: Optional[Callable[..., Any]] = None


_hooks = _Hooks()
_lock = threading.Lock()


def install_logging(client: LogSpyClient, logger: Optional[logging.Logger] = None, level: int = logging.NOTSET) -> Optional[LogSpyHandler]:
    """Adds a ``LogSpyHandler`` to ``logger`` (the root logger by default)."""
    try:
        with _lock:
            if _hooks.handler is not None:
                return _hooks.handler
            target = logger or logging.getLogger()
            handler = LogSpyHandler(client, level)
            target.addHandler(handler)
            _hooks.handler = handler
            _hooks.logger = target
            return handler
    except Exception:
        return None


def install_excepthooks(client: LogSpyClient) -> bool:
    """Records uncaught exceptions of the main thread and of other threads, then
    calls the hook that was there before."""
    try:
        with _lock:
            if _hooks.our_excepthook is not None:
                return True
            prev = sys.excepthook
            prev_thread = getattr(threading, "excepthook", None)

            def excepthook(exc_type: Any, exc: Any, tb: Any) -> None:
                try:
                    if exc is not None:
                        if exc.__traceback__ is None and tb is not None:
                            exc = exc.with_traceback(tb)
                        client.log("error", ["Uncaught exception", exc])
                except Exception:
                    pass
                try:
                    prev(exc_type, exc, tb)
                except Exception:
                    pass

            _hooks.prev_excepthook = prev
            _hooks.our_excepthook = excepthook
            sys.excepthook = excepthook

            if prev_thread is not None:

                def thread_hook(args: Any) -> None:
                    try:
                        exc = args.exc_value
                        if exc is not None:
                            name = getattr(args.thread, "name", "thread")
                            client.log("error", ["Uncaught exception in thread %s" % name, exc])
                    except Exception:
                        pass
                    try:
                        prev_thread(args)
                    except Exception:
                        pass

                _hooks.prev_thread_hook = prev_thread
                _hooks.our_thread_hook = thread_hook
                threading.excepthook = thread_hook
            return True
    except Exception:
        return False


def uninstall() -> None:
    """Removes the handler and restores the exception hooks."""
    try:
        with _lock:
            if _hooks.handler is not None and _hooks.logger is not None:
                _hooks.logger.removeHandler(_hooks.handler)
            _hooks.handler = None
            _hooks.logger = None
            if _hooks.our_excepthook is not None:
                if sys.excepthook is _hooks.our_excepthook and _hooks.prev_excepthook is not None:
                    sys.excepthook = _hooks.prev_excepthook
                _hooks.our_excepthook = None
            if _hooks.our_thread_hook is not None:
                if threading.excepthook is _hooks.our_thread_hook and _hooks.prev_thread_hook is not None:
                    threading.excepthook = _hooks.prev_thread_hook
                _hooks.our_thread_hook = None
    except Exception:
        pass
