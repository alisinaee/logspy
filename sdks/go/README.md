# LOGSPY for Go

Send the logs and HTTP calls of a Go program to a [LOGSPY](../../README.md) server, and see them live in the LOGSPY panel. Secrets are hidden on the device, before anything is kept or sent.

- Module: `github.com/alisinaee/logspy/sdks/go` (package `logspy`), version `0.1.0`
- SDK id `logspy-go`; the room is named `{os}/{osVersion} logspy-go/0.1.0`
- One dependency: [`github.com/coder/websocket`](https://github.com/coder/websocket). Go 1.21 or newer.
- **Disabled by default.** Without `Enabled: true` and a `Server`, it installs no hook, opens no socket and allocates no buffer.
- It never panics into your program and never returns an error from a logging call.

## Install

```sh
go get github.com/alisinaee/logspy/sdks/go
```

## Use

```go
package main

import (
	"log"
	"log/slog"
	"io"
	"net/http"
	"os"

	logspy "github.com/alisinaee/logspy/sdks/go"
)

func main() {
	logspy.Start(logspy.Config{
		Enabled: os.Getenv("LOGSPY_SERVER") != "",
		Server:  os.Getenv("LOGSPY_SERVER"), // e.g. "192.168.1.20:6752"
		Project: "shop",
	})
	defer logspy.Stop()
	defer logspy.Recover() // records a panic of main, and stops it

	// log/slog: records each record, then calls the handler you had.
	slog.SetDefault(slog.New(logspy.NewHandler(slog.Default().Handler())))
	slog.Info("started", "port", 8080)

	// The standard log package, or anything that takes an io.Writer.
	log.SetOutput(io.MultiWriter(os.Stderr, logspy.Writer(logspy.LevelLog)))

	// Network capture: wrap the transport of a client.
	client := &http.Client{Transport: logspy.NewTransport(nil)}
	_, _ = client.Get("https://example.com/api?token=secret") // shows as ?token=%3Credacted%3E

	// Direct calls.
	logspy.Log(logspy.LevelWarn, "disk almost full", map[string]any{"free_mb": 12})
	logspy.Route("push", "page", "Checkout", "/checkout")
	logspy.Identify("user-42", map[string]string{"plan": "pro"})

	// A goroutine that records its panic instead of stopping the program.
	logspy.Go(func() { /* work */ })
}
```

You can also keep a client of your own: `c := logspy.New(cfg); c.Start(); c.Handler(next); c.Writer(level); c.Transport(base)`.

## Config

| Field | Default | |
| ----- | ------- | - |
| `Enabled`, `Server` | off | Both are needed. `Server` is `host:port`, optionally with `http://`, `https://` and a path prefix. |
| `Project` | `default` | The group of the room. |
| `SSL` | from the scheme, else off | `logspy.Bool(true)` forces `https`/`wss`. |
| `Secret` | | Room password. |
| `IngestKey` | | Sent as `X-LogSpy-Key` for the settings request. |
| `Title` | the device name | |
| `Tracking` | `TrackingAlways` | `TrackingOnDemand` records nothing until `Resume()`. |
| `DisableRemoteControl` | false | Leaves `tracking`, `recording` and `actions` out of the room tags. |
| `RedactHeaders`, `RedactBodyKeys`, `RedactQueryParams`, `RedactPatterns` | the defaults | A non-nil list replaces the defaults (see `DefaultHeaders()`, `DefaultKeys()`, `DefaultPatterns()`). Names the server's privacy settings add are merged in. |
| `MaxBodyBytes` | 2 MB | Larger text bodies are cut to 200 KB; binary ones are replaced by a note. |
| `OS`, `OSVersion` | detected | Override the room name. |

## What it does

- **Redaction on the device** of headers, body keys, query parameters, URLs (also relative, and quoted inside text), log lines, errors, routes and traits. It uses the same rules and test vectors as the other SDKs (`packages/logspy/test/format/vectors*.json`).
- **History**: the last 5,000 messages (about 24 MB) are kept. When the panel opens the device (`debugger-online`), everything after the id it already has is sent.
- **Reconnect** after 2 s, times 1.5 on each failure, up to 30 s, reset on `connect`. **Heartbeat**: a `ping` after 5 s of silence, and a reconnect after 10 s without any incoming frame.
- **Network capture** never alters a request. It reads a copy of the body (`GetBody`), and the response body is passed through byte for byte. Rows share one `id` and go through `readyState` 1, 2 and 4. A failed call has status 0.
- **Panel requests** answered: `debugger-online`, `refresh` of `system`, `atom-detail`, `atom-getter`, and `debug` commands (`/help`, `/info`).

## Test

```sh
go vet ./... && go test ./...
```

## License

MIT, see [LICENSE](LICENSE).
