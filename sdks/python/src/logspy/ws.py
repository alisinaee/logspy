"""A small dependency-free WebSocket client (RFC 6455): text frames, ping/pong,
close, fragmentation. Enough for the LOGSPY room socket."""

from __future__ import annotations

import base64
import hashlib
import os
import socket
import ssl as _ssl
import struct
import threading
from typing import Optional, Tuple
from urllib.parse import urlsplit

_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"


class WebSocketError(Exception):
    pass


class WebSocket:
    def __init__(self, url: str, connect_timeout: float = 10.0) -> None:
        self.url = url
        self.connect_timeout = connect_timeout
        self._sock: Optional[socket.socket] = None
        self._buf = bytearray()
        self._send_lock = threading.Lock()
        self._frag_op = 0
        self._frag = bytearray()
        self.closed = False

    def connect(self) -> None:
        parts = urlsplit(self.url)
        secure = parts.scheme == "wss"
        host = parts.hostname or ""
        port = parts.port or (443 if secure else 80)
        raw = socket.create_connection((host, port), timeout=self.connect_timeout)
        try:
            raw.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        except Exception:
            pass
        sock: socket.socket = raw
        try:
            if secure:
                sock = _ssl.create_default_context().wrap_socket(raw, server_hostname=host)
            key = base64.b64encode(os.urandom(16)).decode()
            path = parts.path or "/"
            if parts.query:
                path += "?" + parts.query
            host_header = host if parts.port is None else "%s:%d" % (host, port)
            request = (
                "GET %s HTTP/1.1\r\nHost: %s\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                "Sec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n\r\n" % (path, host_header, key)
            )
            sock.sendall(request.encode("ascii"))
            data = bytearray()
            while b"\r\n\r\n" not in data:
                chunk = sock.recv(4096)
                if not chunk:
                    raise WebSocketError("handshake closed")
                data += chunk
                if len(data) > 65536:
                    raise WebSocketError("handshake too large")
            head, _, rest = bytes(data).partition(b"\r\n\r\n")
            lines = head.decode("latin-1").split("\r\n")
            if len(lines) == 0 or " 101" not in lines[0]:
                raise WebSocketError("handshake refused: %s" % (lines[0] if lines else ""))
            headers = {}
            for line in lines[1:]:
                name, _, value = line.partition(":")
                headers[name.strip().lower()] = value.strip()
            expected = base64.b64encode(hashlib.sha1((key + _GUID).encode()).digest()).decode()
            if headers.get("sec-websocket-accept") != expected:
                raise WebSocketError("bad accept key")
            self._buf = bytearray(rest)
            self._sock = sock
        except BaseException:
            try:
                sock.close()
            except Exception:
                pass
            raise

    # -- sending ---------------------------------------------------------
    def _send_frame(self, opcode: int, payload: bytes) -> None:
        sock = self._sock
        if sock is None or self.closed:
            raise WebSocketError("not connected")
        header = bytearray([0x80 | opcode])
        n = len(payload)
        if n < 126:
            header.append(0x80 | n)
        elif n < 65536:
            header.append(0x80 | 126)
            header += struct.pack("!H", n)
        else:
            header.append(0x80 | 127)
            header += struct.pack("!Q", n)
        mask = os.urandom(4)
        header += mask
        masked = bytes(b ^ mask[i % 4] for i, b in enumerate(payload)) if n < 4096 else _mask_big(payload, mask)
        with self._send_lock:
            sock.sendall(bytes(header) + masked)

    def send_text(self, text: str) -> None:
        self._send_frame(0x1, text.encode("utf-8"))

    # -- receiving -------------------------------------------------------
    def _need(self, n: int, timeout: float) -> bool:
        """Fills the buffer to ``n`` bytes. False on timeout."""
        sock = self._sock
        if sock is None:
            raise WebSocketError("not connected")
        while len(self._buf) < n:
            sock.settimeout(timeout)
            try:
                chunk = sock.recv(65536)
            except (socket.timeout, _ssl.SSLWantReadError):
                return False
            if not chunk:
                raise WebSocketError("connection closed")
            self._buf += chunk
        return True

    def recv(self, timeout: float = 1.0) -> Optional[str]:
        """The next text message, or ``None`` when nothing arrived in ``timeout``
        seconds. Raises ``WebSocketError`` when the socket is closed. Any frame
        (also ping/pong) returns ``""`` so that callers can count it as liveness."""
        if not self._need(2, timeout):
            return None
        b0, b1 = self._buf[0], self._buf[1]
        length = b1 & 0x7F
        offset = 2
        if length == 126:
            if not self._need(4, timeout):
                return None
            length = struct.unpack("!H", bytes(self._buf[2:4]))[0]
            offset = 4
        elif length == 127:
            if not self._need(10, timeout):
                return None
            length = struct.unpack("!Q", bytes(self._buf[2:10]))[0]
            offset = 10
        masked = bool(b1 & 0x80)
        if masked:
            offset += 4
        if length > 64 * 1024 * 1024:
            raise WebSocketError("frame too large")
        if not self._need(offset + length, timeout):
            return None
        payload = bytes(self._buf[offset:offset + length])
        if masked:
            payload = _mask_big(payload, bytes(self._buf[offset - 4:offset]))
        del self._buf[:offset + length]
        fin = bool(b0 & 0x80)
        opcode = b0 & 0x0F
        if opcode == 0x9:
            try:
                self._send_frame(0xA, payload)
            except Exception:
                pass
            return ""
        if opcode == 0xA:
            return ""
        if opcode == 0x8:
            self.closed = True
            try:
                self._send_frame(0x8, payload[:2])
            except Exception:
                pass
            raise WebSocketError("closed by server")
        if opcode in (0x1, 0x2):
            self._frag_op = opcode
            self._frag = bytearray(payload)
        elif opcode == 0x0:
            self._frag += payload
        if fin and opcode in (0x0, 0x1, 0x2):
            data = bytes(self._frag)
            self._frag = bytearray()
            if self._frag_op == 0x1:
                return data.decode("utf-8", errors="replace")
            return ""
        return ""

    def close(self) -> None:
        sock = self._sock
        if sock is None:
            return
        try:
            if not self.closed:
                self._send_frame(0x8, struct.pack("!H", 1000))
        except Exception:
            pass
        self.closed = True
        try:
            sock.shutdown(socket.SHUT_RDWR)
        except Exception:
            pass
        try:
            sock.close()
        except Exception:
            pass
        self._sock = None


def _mask_big(payload: bytes, mask: bytes) -> bytes:
    n = len(payload)
    if n == 0:
        return payload
    key = (mask * (n // 4 + 1))[:n]
    return (int.from_bytes(payload, "big") ^ int.from_bytes(key, "big")).to_bytes(n, "big")
