# Security and privacy

LOGSPY is a tool for debugging your own app. It is off unless you turn it on. This page says what leaves the device when it is on, what is hidden, and how to keep it contained.

## What leaves the device

Only when LOGSPY is on, and only to the server you configured:

- Console lines: `print`, `debugPrint`, `LogSpy.log`, Talker lines, Flutter errors and uncaught errors, with stack traces. Values passed as `data` are sent too.
- Network calls: method, URL, request and response headers, request and response bodies, status and timing.
- Navigation: route names and paths, for pages, dialogs and sheets.
- `SharedPreferences` values, when the panel opens the Storage view. Keys that start with `logspy.` are left out.
- Device facts: device and OS names and versions, app name and version, screen size and locale.
- A recording, when a person uploads one. It holds console lines and finished requests.

LOGSPY has no analytics. It does not talk to any server except yours.

## Redaction

Headers named `Authorization`, `Cookie`, `Set-Cookie`, `Proxy-Authorization`, `X-Api-Key`, `X-Auth-Token` and `X-Access-Token` are replaced by `<redacted>` before they leave the device. The match ignores case, also for the names you add. A copied cURL command keeps them redacted.

Add your own:

```dart
capture: const LogSpyCapture(
  redactHeaders: {...LogSpyCapture.defaultRedactedHeaders, 'x-session'},
),
```

**Bodies, URLs, query strings and console lines are not redacted.** A token in a JSON body or in a `?token=` query reaches the server as it is. Protect those yourself:

- `ignoreUrls: ['/login', '/payment']` skips every request whose URL contains one of the strings.
- `LogSpy.pause()` and `LogSpy.resume()` around a sensitive screen stop all recording and sending in between.
- `maxBodyBytes` caps how much of a body is kept. The default is 2 MB.
- `capture: LogSpyCapture(storage: false)` stops answering storage requests.

```dart
LogSpy.pause();
await showCardForm();
LogSpy.resume();
```

## Pause

`LogSpy.pause()` stops new console lines, errors, requests and route steps from being recorded or sent. A request that started before the pause and ends during it is marked finished: its status is kept, its response headers and body are not. A request still running when you call `resume()` is recorded as usual. Messages already recorded stay in the device's buffer, in the viewer and in the server. Pause does not delete them.

## Release builds

LOGSPY is off unless both `LOGSPY_ENABLED=true` and `LOGSPY_SERVER` are set at build time. A store build without the flags has no hooks, no socket and no button.

- Set the flags only in debug, QA and internal builds. Keep the `--dart-define-from-file` file out of your release pipeline.
- Flags are compiled into the app. `LOGSPY_SECRET` and the server address can be read from a build that has them. Do not ship such a build to the public.
- The package code is still in the binary when the flags are off. It does nothing.
- `dart run logspy:setup` changes platform files. Android cleartext goes only to the debug and profile manifests. The iOS `NSAllowsLocalNetworking` key and the macOS entitlement stay in release builds. If you pass a named host over plain `http`, the iOS per-host exception also ships in release. Setup warns about it. Remove it or use `--ssl`.

## Server exposure

The panel shows everything a device sends, including bodies.

- Run the server on your own network or a VPN. Do not expose port 6752 to the internet without TLS and a password.
- Set a panel password on the server. `logspy_mcp` signs in with it through `--password` or `LOGSPY_PASSWORD`.
- On a server without a password, anyone who can reach it can open the panel and see every device. A room with a secret asks for it first.
- Use `https` and `wss` when traffic leaves a trusted network. Set `LOGSPY_SSL=true`.
- Recordings are stored on the server. Delete the ones you do not need.

## Panel password

The panel password is a setting of the server, not of the app. The panel asks for it when you open it. The Dart client does not send it. Only `logspy_mcp` does, because it joins as a debugger like the panel does.

## Room secret

`LOGSPY_SECRET` (or `LogSpyConfig.secret`) locks one device. The app creates its room with `useSecret: true` and the secret. The panel asks for the secret before it opens that device. It protects single devices on a server that many people use. It is not a replacement for the panel password, and it travels in the join URL, so use TLS when it matters.

## Agents

`logspy_mcp` is read-only. It never sends `debug` or any request that changes the device. It can still read everything above, and what an agent reads goes to its model provider. See [AI agents](agents.md).
