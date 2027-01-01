# LOGSPY Python SDK

Remote debugging SDK for Python apps targeting LOGSPY Wire Protocol v1. Package `logspy`, SDK id `logspy-python`. It has no required dependencies (the WebSocket client is built in). Python 3.9+.

> It is **off by default**. With `enabled=False` or an empty `server` it installs no hook, starts no thread, opens no socket and allocates no buffer.

## Install

Not on PyPI yet. From a checkout:

```sh
pip install ./sdks/python                 # core
pip install "./sdks/python[requests]"     # optional: also installs requests (httpx, urllib3 work the same way)
```

## Usage

```python
import logging
import logspy

logspy.start(logspy.LogSpyConfig(
    enabled=True,
    server="192.168.1.20:6752",
    project="my-python-app",
    title="Worker 1",
))

logging.getLogger(__name__).info("App launched")   # captured by the logging handler
logspy.log("token:", "abc123")                      # direct call; the value is redacted
logspy.identify("user-42", {"plan": "pro"})
logspy.route("push", "Checkout", "/checkout")
logspy.pause(); logspy.resume()                     # around sensitive code
logspy.stop()
```

`start()` takes `capture_logging`, `capture_errors` and `capture_network` (all `True`):

- **Logging**: a `logging.Handler` on the root logger (`LogSpyHandler`, or `logspy.install_logging(client, logger)`). `exc_info` is sent as an error atom.
- **Errors**: `sys.excepthook` and `threading.excepthook` record uncaught exceptions, then call the previous hook.
- **Network**: `requests`, `urllib3` and `httpx` (sync and async) are wrapped when installed. The hooks only read: they call the original function with the same arguments, never change a request or response, never consume a stream (those show as `(stream)`) and never raise into the app. `urllib3` calls made through `requests` are recorded once.

### Config

| Field | Default | |
| --- | --- | --- |
| `enabled` | `False` | Must be `True` and `server` set. |
| `server` | `""` | `host:port`, optionally with `http(s)://` and a path prefix. |
| `project`, `title` | `"default"`, `"Python App"` | Room group and title. |
| `ssl` | `None` | `None` follows the scheme of `server`, else plain. |
| `secret`, `ingest_key` | `None` | Room secret; `X-LogSpy-Key` for the settings call. |
| `tracking` | `"always"` | `"on-demand"` starts paused. |
| `remote_control` | `True` | `False` leaves out `tracking`, `recording`, `actions` tags. |
| `redact_headers`, `redact_body_keys`, `redact_query_params`, `redact_patterns` | protocol defaults | See below. |
| `max_body_bytes` | 2 MB | Longer text bodies keep only the first 200 KB. |

### Privacy

Secrets are redacted on the device before they are buffered or sent: default secret headers, body keys and query parameters, plus secrets found by shape in any text (JWTs, `Bearer`/`Basic`, `name=value`, URL passwords, card numbers). `phone` and `iran_national_id` can be added to `redact_patterns`. The rules pass the shared `vectors.json` and `vectors_parts.json` tests.

## Behaviour

Room name `{os}/{osVersion} logspy-python/0.1.0`. Reconnect backoff 2 s × 1.5 up to 30 s (reset on `connect`), ping after 5 s of silence, reconnect after 10 s without frames, the last 5,000 messages (about 24 MB) replayed on `debugger-online`.

## Tests

```sh
pip install pytest requests httpx urllib3
pytest sdks/python
```

The redaction tests read `packages/logspy/test/format/*.json`, so run them from a full checkout. The integration tests start a small fake LOGSPY server in-process.

## Not (yet) supported

`print()`/stdout capture, recordings upload, `/record`, `/run`, `/mock`, `/storage` and `/settings` commands, the extra 500-message route/error history, and websocket-row capture. `/help`, `/status` and `/tracking on|off` work.

## License

MIT, see [LICENSE](LICENSE).
