# Security and privacy

LOGSPY is a tool for debugging your own app. It is off unless you turn it on. This page says what leaves the device when it is on, what is hidden, and how to keep it contained.

![On-device redaction pipeline scrubbing headers, nested JSON/form/multipart/WebSocket bodies, URLs, routes, errors, and SharedPreferences before leaving the device](assets/redaction-security.svg)

## What leaves the device

Only when LOGSPY is on, and only to the server you configured:

- Console lines: `print`, `debugPrint`, `LogSpy.log`, Talker lines, Flutter errors and uncaught errors, with stack traces. Values passed as `data` are sent too.
- Network calls: method, URL, request and response headers, request and response bodies, status and timing.
- Navigation: route names and paths, for pages, dialogs and sheets.
- WebSocket messages, for sockets you wrap in `LogSpyWebSocketChannel`.
- The user id and traits you pass to `LogSpy.identify`, and the names of your actions. Everyone who can open the device list sees them.
- `SharedPreferences` values, when the panel opens the Storage view, with secrets hidden. Keys that start with `logspy.` are left out.
- Device facts: device and OS names and versions, app name and version, screen size and locale.
- A recording, when a person saves one on the device, in the panel, from the command line or through an agent. It holds console lines and finished requests.

With `LogSpyTracking.onDemand`, logs, requests and routes leave the device only while tracking is on. Its name, user, action names and system details are sent all the time.

With `keepLastRun`, the end of each run is also written to the app's private storage on the device (the browser's local storage on the web), already redacted.

LOGSPY also keeps the room's address there for up to 24 hours (on the web in the tab's session storage), so a restart keeps the debug link. Whoever has the link and can reach the server can watch the device, so treat it like a key.

LOGSPY has no analytics. It does not talk to any server except yours.

## Redaction

LOGSPY replaces secrets with `<redacted>` in its own copy, before anything is kept or sent. Your app's requests and responses never change.

**Headers.** Headers named `Authorization`, `Cookie`, `Set-Cookie`, `Proxy-Authorization`, `X-Api-Key`, `X-Auth-Token`, `X-Access-Token`, `X-Csrf-Token`, `X-Xsrf-Token`, `X-Session-Token` and `X-Session-Id` are replaced by `<redacted>` before they leave the device. The match ignores case, also for the names you add. A copied cURL command keeps them redacted.

**Bodies.** The fields `password`, `passwd`, `pwd`, `new_password`, `old_password`, `current_password`, `confirm_password`, `secret`, `client_secret`, `client_assertion`, `private_key`, `authorization`, `cookie`, `set_cookie`, `jwt`, `bearer_token`, `access_token`, `refresh_token`, `id_token`, `auth_token`, `session_id`, `session_token`, `csrf_token`, `xsrf_token`, `token`, `api_key`, `apikey`, `otp`, `pin`, `cvv` and `cvv2` are replaced in JSON at any depth, in form bodies, in multipart text fields and in WebSocket text messages. Case, `_` and `-` do not count, so `accessToken` and `ACCESS-TOKEN` are replaced as well. This also goes for the names you add.

**URLs.** The same names are replaced in query and fragment parameters, in URLs inside headers such as `Referer`, in route paths, and in Flutter and uncaught error messages. Passwords in URL user-info (`user:pass@host`) are always hidden too.

**Stored values.** A `SharedPreferences` value is replaced when its name, or the end of its name, is one of the names for bodies, as in `auth.token`, `userToken` or `maps_api_key`. Words are split at punctuation and at capital letters, so `token_expiry` is not replaced. In a value that holds JSON, the fields with such a name are replaced, and any custom `redactor` runs on stored values as well.

Add your own:

```dart
capture: const LogSpyCapture(
  redactHeaders: {...LogSpyCapture.defaultRedactedHeaders, 'x-session'},
  redactBodyKeys: {...LogSpyCapture.defaultRedactedBodyKeys, 'card_number'},
  redactQueryParams: {...LogSpyCapture.defaultRedactedQueryParams, 'signature'},
),
```

For anything else, pass `redactor`. It gets the text of every recorded body and the URL, and returns the text to keep, or `null` to leave it alone:

```dart
capture: LogSpyCapture(
  redactor: (body, url) => body.replaceAll(RegExp(r'\b\d{16}\b'), '<card>'),
),
```

If it throws, LOGSPY records `<redacted>` in place of the body.

**What is not redacted:** console lines, values you pass as `data`, stored values with other names, bodies that are neither JSON nor forms (XML, HTML, plain text, event streams), and a URL nested inside another URL's parameter. Protect those yourself:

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

`LogSpy.pause()` stops new console lines, errors, requests and route steps from being recorded or sent, and the panel gets no answer when it asks for stored values. A request that started before the pause and ends during it is marked finished: its status is kept, its response headers and body are not. A request still running when you call `resume()` is recorded as usual. Messages already recorded stay in the device's buffer, in the viewer and in the server. Pause does not delete them.

## Remote control

From 1.1.0, someone in the panel can turn tracking on and off, start and save recordings, and run the actions your app added with `LogSpy.addAction`. They cannot do anything else: LOGSPY never runs code sent from the panel.

- The app's `LogSpy.pause()` always wins. Tracking turned on from the panel captures nothing while the app has paused.
- An action does whatever you wrote in it, for anyone who can open the panel. Do not add one that deletes real data or moves money.
- A device with a room secret asks for it before it takes a command.
- `LogSpyConfig(remoteControl: false)` turns this off. The panel can then only read.

## Release builds

LOGSPY is off unless both `LOGSPY_ENABLED=true` and `LOGSPY_SERVER` are set at build time. A store build without the flags has no hooks, no socket and no button.

- Set the flags only in debug, QA and internal builds. Keep the `--dart-define-from-file` file out of your release pipeline.
- Flags are compiled into the app. `LOGSPY_SECRET` and the server address can be read from a build that has them. Do not ship such a build to the public.
- The package code is still in the binary when the flags are off. It does nothing.
- `dart run logspy:setup` changes platform files. Android cleartext goes only to the debug and profile manifests. The iOS `NSAllowsLocalNetworking` key and the macOS entitlement stay in release builds. If you pass a named host over plain `http`, the iOS per-host exception also ships in release. Setup warns about it. Remove it or use `--ssl`.

## Server exposure

The panel shows everything a device sends, including bodies.

- Run the server on your own network or a VPN. Do not expose port 6752 to the internet without TLS and a password.
- Set a panel password on the server. `logspy_mcp` and the `logspy` command read it from `LOGSPY_PASSWORD`.
- On a server without a password, anyone who can reach it can open the panel and see every device. A room with a secret asks for it first.
- Use `https` and `wss` when traffic leaves a trusted network. Set `LOGSPY_SSL=true`.
- Recordings are stored on the server. Delete the ones you do not need.

## Panel password

The panel password is a setting of the server, not of the app. The panel asks for it when you open it. The Dart client does not send it. Only `logspy_mcp` and the `logspy` command do, because they join as debuggers like the panel does.

## Room secret

`LOGSPY_SECRET` (or `LogSpyConfig.secret`) locks one device. The app creates its room with `useSecret: true` and the secret. The panel asks for the secret before it opens that device. The debug link then opens the device list, and never holds the secret. It protects single devices on a server that many people use. It is not a replacement for the panel password, and it travels in the join URL, so use TLS when it matters.

## Agents

`logspy_mcp` is read-only unless you start it with `--allow-control`. With it, an agent can also turn tracking on and off, record, and run the app's actions. In both cases it can read everything above, and what an agent reads goes to its model provider. Text from devices is marked as untrusted, which lowers the risk of a log line steering the agent but does not remove it. See [AI agents](agents.md).
