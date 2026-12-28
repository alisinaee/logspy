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
- Screenshots, only with `allowScreenshot: true` (off by default): on `/screenshot`, in an issue report a person sends, and with error reports when the `reports.autoScreenshot` setting is on. Text rules do not apply to pictures; wrap private widgets in `LogSpyMask`.
- Performance data (frame times, jank, startup marks, memory), only with `LogSpyCapture(performance: true)` (off by default), when someone asks with `/perf`.

With `LogSpyTracking.onDemand`, logs, requests and routes leave the device only while tracking is on. Its name, user, action names and system details are sent all the time.

With `keepLastRun`, the end of each run is also written to the app's private storage on the device (the browser's local storage on the web), already redacted.

LOGSPY also keeps the room's address there for up to 24 hours (on the web in the tab's session storage), so a restart keeps the debug link. Whoever has the link and can reach the server can watch the device, so treat it like a key.

With [reports](reports.md) on, errors and failed requests are sent too, also when nobody is watching. They are off by default.

LOGSPY has no analytics. It does not talk to any server except yours.

## Redaction

LOGSPY replaces secrets with `<redacted>` in its own copy, before anything is kept or sent. Your app's requests and responses never change, unless you set `allowNetworkMock: true`. If hiding a value fails, the whole value becomes `<redacted>`.

It works in two steps, on everything: console lines and the values you pass as `data`, tags, stack traces and errors, routes and page addresses, request and response bodies, headers, URLs, WebSocket messages, stored values, recordings, the logs of the last run and the on-device viewer. First the secret names below, then the [text patterns](#text-patterns), then your own function.

**Headers.** Headers named `Authorization`, `Cookie`, `Set-Cookie`, `Proxy-Authorization`, `X-Api-Key`, `X-Auth-Token`, `X-Access-Token`, `X-Csrf-Token`, `X-Xsrf-Token`, `X-Session-Token`, `X-Session-Id` and `X-LogSpy-Key` are replaced by `<redacted>` before they leave the device. The match ignores case, also for the names you add. A header with one of the names for bodies below, such as `token`, is hidden too. A copied cURL command keeps them redacted.

**Bodies.** The fields `password`, `passwd`, `pwd`, `new_password`, `old_password`, `current_password`, `confirm_password`, `secret`, `client_secret`, `client_assertion`, `private_key`, `authorization`, `cookie`, `set_cookie`, `jwt`, `bearer_token`, `access_token`, `refresh_token`, `id_token`, `auth_token`, `session_id`, `session_token`, `csrf_token`, `xsrf_token`, `token`, `api_key`, `apikey`, `otp`, `pin`, `cvv` and `cvv2` are replaced in JSON at any depth, in form bodies, in multipart text fields and in WebSocket text messages. Case, `_` and `-` do not count, so `accessToken` and `ACCESS-TOKEN` are replaced as well. This also goes for the names you add.

**URLs.** The same names are replaced in query and fragment parameters, in URLs inside headers such as `Referer`, in route paths, and in Flutter and uncaught error messages. Passwords in URL user-info (`user:pass@host`) are always hidden too.

**Logged values.** In the maps and objects you log, and in the values you open in the panel, the value under one of the names for bodies is replaced. So is the part after a part that names a secret, as in `LogSpy.log('token:', data: token)` or `LogSpy.log('password', data: pin)`. Nothing, `true`, `false` and an empty string stay.

**Stored values.** A `SharedPreferences` value is replaced when its name, or the end of its name, is one of the names for bodies, as in `auth.token`, `userToken` or `maps_api_key`. Words are split at punctuation and at capital letters, so `token_expiry` is not replaced. In a value that holds JSON, the fields with such a name are replaced. The text patterns and any custom `redactor` run on stored values as well.

Add your own:

```dart
capture: const LogSpyCapture(
  redactHeaders: {...LogSpyCapture.defaultRedactedHeaders, 'x-session'},
  redactBodyKeys: {...LogSpyCapture.defaultRedactedBodyKeys, 'card_number'},
  redactQueryParams: {...LogSpyCapture.defaultRedactedQueryParams, 'signature'},
),
```

### Text patterns

Some secrets are known by their shape, wherever they are. `redactPatterns` picks which ones LOGSPY looks for.

| Pattern | Default | What it hides |
| ------- | ------- | ------------- |
| `jwt` | on | JSON web tokens. |
| `authScheme` | on | What follows `Bearer` or `Basic`, when it looks like a credential. |
| `namedValue` | on | The value in `password=…`, `token: …` or `"api_key":"…"`, for every secret name, header names included. |
| `urlUserinfo` | on | The password in `scheme://user:password@host`. |
| `card` | on | Card numbers of 13 to 19 digits that pass the Luhn check. |
| `phone` | off | `+` international numbers and Iranian `09` numbers. |
| `iranNationalId` | off | Iranian national ids with a valid check digit. |

```dart
capture: const LogSpyCapture(
  redactPatterns: {...LogSpyCapture.defaultRedactPatterns, LogSpyPattern.phone},
),
```

An empty set turns the patterns off. The secret names still count.

For anything else there are two functions of your own. `redactor` gets the text of every recorded body and stored value, with the URL, and `consoleRedactor` gets every console text. Both return the text to keep, or `null` to leave it alone:

```dart
capture: LogSpyCapture(
  redactor: (body, url) => body.replaceAll(RegExp(r'AC-\d{8}'), '<account>'),
  consoleRedactor: (text) => text.replaceAll(RegExp(r'AC-\d{8}'), '<account>'),
),
```

If one of them throws, LOGSPY records `<redacted>` in place of the text.

### The server's privacy policy

The server's [Admin Panel](admin-panel.md) (`/#/settings`) holds settings for every device, among them extra header names, field names, patterns, body limits, ignored URLs and capture switches. A device asks for them each time it connects, before it sends anything, and again when the server says they changed. The room tags `privacy` and `settings` show the version it applies.

What the app's own code limits, the panel cannot open: for redaction, limits and capture the server can only add names and patterns, lower limits and turn channels off. It can also turn remote control off. It can show the floating button, change the look and keep the last run on the device; see [how they join](admin-panel.md#how-the-app-and-the-panel-join).

A device keeps the settings it read last, also over a restart, and uses them when the server cannot be asked. A device that never got them uses the app's own rules. Test a change in [LOGSPY Lab](lab.md) before you publish it.

Saving needs `AUTH_PASSWORD` on the server. Reading a project's settings needs no password, so [never put secrets in them](admin-panel.md#password-and-what-others-can-read).

What was logged before the first answer arrived is checked again before it is sent. The list in the on-device viewer keeps what it had.

**What is not redacted:** a secret that has no secret name and no known shape, such as a password on its own in a sentence, and everything inside an image or another binary file. A URL nested inside another URL's parameter is only checked against the patterns. `identify` values are checked against the patterns, not the names. Protect the rest yourself:

- `ignoreUrls: ['/login', '/payment']` skips every request whose URL contains one of the strings.
- `LogSpy.pause()` and `LogSpy.resume()` around a sensitive screen stop all recording and sending in between.
- `maxBodyBytes` caps how much of a body is kept, 2 MB by default. Of a longer text body LOGSPY keeps the first 200 KB (`bodyPreviewBytes`). `urlLimits` sets a limit for some URLs, and 0 keeps no bodies of them.
- `capture: LogSpyCapture(storage: false)` stops answering storage requests.

```dart
LogSpy.pause();
await showCardForm();
LogSpy.resume();
```

## Reports stored on the server

Reports are off until an admin switches them on. While on, the server keeps in `data/reports.db`:

- the message, stack and type of errors, and method, URL, status and timing of failed requests;
- the screen, app version, device model, OS, the device's room address and the `identify` user id;
- up to 50 log lines, screens and requests from before the error.

No request or response bodies, headers, stored values or room secrets. The text is redacted on the device, but the file is not encrypted, and what redaction misses is stored. Reports are kept 30 days (`REPORTS_KEEP_DAYS`), and you can delete issues in the panel. Full list: [what a report contains](reports.md#what-a-report-contains).

`POST /api/v1/reports/events` takes posts **without a login**, so anyone who can reach the server can add reports for a project that has them on, also false ones. It is limited to 600 posts a minute from one address, 256 KB a post and 20,000 stored events, and old events give way to new ones. Keep the server on a private network.

Use a password. Without `AUTH_PASSWORD` anyone who can reach the server can read, resolve and delete issues. An app that must never report sets `allowReports: false`.

## Pause

`LogSpy.pause()` stops new console lines, errors, requests and route steps from being recorded or sent, and the panel gets no answer when it asks for stored values. A request that started before the pause and ends during it is marked finished: its status is kept, its response headers and body are not. A request still running when you call `resume()` is recorded as usual. Messages already recorded stay in the device's buffer, in the viewer and in the server. Pause does not delete them.

## Remote control

From 1.1.0, someone in the panel can turn tracking on and off, start and save recordings, and run the actions your app added with `LogSpy.addAction`. When the app allows it, they can also take a screenshot (`/screenshot`, `allowScreenshot`), add mock network rules (`/mock`, `allowNetworkMock`) and edit `SharedPreferences` (`/storage set|del`, `allowStorageEdit`). All three are off by default. They cannot do anything else: LOGSPY never runs code sent from the panel.

- The app's `LogSpy.pause()` always wins. Tracking turned on from the panel captures nothing while the app has paused.
- An action does whatever you wrote in it, for anyone who can open the panel. Do not add one that deletes real data or moves money.
- A device with a room secret asks for it before it takes a command.
- `LogSpyConfig(remoteControl: false)` turns this off. The panel can then only read.

## Release builds

LOGSPY is off unless `LOGSPY_ENABLED=true` is set at build time. With that flag and no `LOGSPY_SERVER` it opens no connection, but anyone with the app can open the viewer and read its logs. A store build without the flags has no hooks, no socket and no button.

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

For your own scripts and CI, a server 1.5.1 or newer accepts API tokens made in the panel, limited by their scopes and role, so they do not need the password. `logspy_mcp` and the `logspy` command do not use them. See [Use a token](admin-panel.md#use-a-token).

## Room secret

`LOGSPY_SECRET` (or `LogSpyConfig.secret`) locks one device. The app creates its room with `useSecret: true` and the secret. The panel asks for the secret before it opens that device. The debug link then opens the device list, and never holds the secret. It protects single devices on a server that many people use. It is not a replacement for the panel password, and it travels in the join URL, so use TLS when it matters.

## Agents

`logspy_mcp` is read-only unless you start it with `--allow-control`. With it, an agent can also turn tracking on and off, record, run the app's actions, change server settings and issue status, and take screenshots when the app allows them. In both cases it can read everything above, and what an agent reads goes to its model provider. Text from devices is marked as untrusted, which lowers the risk of a log line steering the agent but does not remove it. See [AI agents](agents.md).
