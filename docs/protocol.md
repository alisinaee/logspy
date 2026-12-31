# Wire protocol

The LOGSPY protocol is version 1.x of the server API. This page is a readable summary for people who want to write another client, for example for a different language. It describes what the Dart device client sends and what it answers. The server does not change.

![Room connection, 5-second ping/pong heartbeat with backoff retry, late-join debugger-online history flush, and on-demand atom-detail expansion](assets/connection-lifecycle.svg)

If the server version changes, check this page again.

`{api}` below is the server address without a scheme, such as `192.168.1.20:6752`. With TLS the schemes are `https://` and `wss://`. Otherwise they are `http://` and `ws://`.

## 1. Create a room

```text
POST {http}{api}/api/v1/room/create?name={deviceName}&group={project}&title={title}
```

Body, as JSON text:

```json
{ "useSecret": false, "secret": "" }
```

The answer holds `data.address` and `data.name`. The `address` is the room id used to join. Treat any answer without an address as a failure and retry.

`name` is the device name, in the format in [section 6](#6-device-name).

## 2. Join the room

```text
GET {ws}{api}/api/v1/ws/room/join
    ?address={address}
    &name=client:{randomId}
    &userId=Client
    &forceCreate=true
    &useSecret={true|false}
    &secret={secret}
```

`randomId` is a short random base-36 string (LOGSPY uses 11 characters). `forceCreate=true` makes the server create the room again with the same id when it forgot it, for example after a restart.

LOGSPY joins the room of its last run again for 24 hours from when the room was made, without creating one, so the debug link keeps working. If the server answers with `error`, or the socket closes before `connect`, it forgets that room and creates a new one. A connection that was cut off stays listed for up to 30 s, so a room can hold two connections of one device. A panel or a tool follows the newest `Client`, which is last.

The server's address is `{api}`. A path prefix is allowed, such as `host/logspy`, because LOGSPY builds every URL as `{scheme}://{api}/api/v1/...`.

## 3. Envelope

Every frame is one JSON text message:

```json
{ "type": "string", "content": "any" }
```

### Device to server

| `type` | `content` | When |
| ------ | --------- | ---- |
| `ping` | `null` | 5 s after connecting and 5 s after each incoming frame |
| `updateRoomInfo` | `{ info: { name, group, tags } }`. See [Tags](#tags). | Right after connecting, and when a tag changes |
| `broadcast` | `{ data: Message }` | Each console, network, system or storage event |
| `message` | `{ data: Message, from: selfConnection, to: debuggerConnection }` | A reply to a panel request, and the history flush |

#### Tags

`tags` is an object of strings. The server passes it to everyone who lists the rooms.

| Tag | Value | When |
| --- | ----- | ---- |
| `title`, `name`, `group` | The label, device name and project | Always |
| `tracking` | `on` or `off` | From 1.1.0. Without it the panel shows no controls |
| `recording` | Start time in milliseconds since the epoch | While recording |
| `user` | The id from `LogSpy.identify` | When set |
| `traits` | A JSON object of strings | When set |
| `actions` | A JSON array of action names, at most 20 | When the app added some |
| `privacy` | The version of the server's privacy policy that the device applies, `0` for none | SDKs with that feature |
| `settings` | The version of the server settings that the device applies, with `+try` while it tries a draft | SDKs with that feature |

With `remoteControl: false` the tags `tracking`, `recording` and `actions` are left out.

A `Message` is:

```json
{ "role": "client", "type": "console", "data": { "id": "k3j2h1g0f9d", "...": "payload" } }
```

`data.id` is a random id added before the payload. When the payload has its own `id` (a network request), the payload's id wins. Replies to `atom-detail-*` and `atom-getter-*` have no `id`.

### Server to device

| `type` | `content` | The device does |
| ------ | --------- | --------------- |
| `connect` | `{ selfConnection, roomConnections[] }` | Saves `selfConnection`. The debugger is the entry whose `userId` is `Debugger`. If it is already there, sends `client-info`. |
| `join` | `{ connection }` | When `connection.userId` is `Debugger`: saves it and sends `client-info`. |
| `leave` | `{ connection }` | When `userId` is `Debugger`: forgets it. |
| `message` | `{ data: Message, from, to }` | Acts only when `to.address` is its own address and `data.type` is a request type from [section 7](#7-requests-the-device-answers). |
| `pong` | | Nothing. Any incoming frame counts as a sign of life. |
| `close`, `error` | | Goes offline and retries. |

Frames that are not JSON text, or have no `type`, are ignored.

## 4. Heartbeat and retry

- Send `ping` 5 s after the last frame (sent or received). If no frame arrives within another 5 s, go offline.
- Retry after 2 s. Multiply the wait by 1.5 on each failure, up to 30 s. Reset the wait after a good connection.
- A mobile app retries at once when it returns to the foreground.
- If creating the room failed, create a new room on the next try. If only the socket failed, keep the room id.
- The room of the last run is the exception until the server sends `connect`. If the socket opened and then ended before that, forget the room and create one. If the socket could not open, try the same room again.

## 5. History flush

The device keeps the last 5,000 broadcast messages, and about 24 MB of their text. Page steps and errors that no longer fit are kept a while longer, up to 500 messages and about 4 MB, the oldest of them going first. When the panel opens a device it sends the request `debugger-online`, with `data.latestId` set to the id of the last message it has. The device then sends every kept message after that id as `message` frames addressed to the panel. If the id is unknown, it sends the whole buffer.

This is why you see what happened before you opened the device. Messages that are only valid for one moment, such as `client-info`, are broadcast with "do not keep" so they do not fill the buffer.

## 6. Device name

The panel and CLI read the OS and the client SDK from the room name:

```text
{os}/{osVersion} {sdk}/{version}
```

- `os` is `android`, `ios`, `ipados`, `macos`, `windows`, `linux` or `web`. On the web it comes from the browser's user agent when available.
- `osVersion` is the OS version. Clients write `0` when unknown.
- `sdk` identifies the LOGSPY client implementation:
  - `logspy` — Flutter / Dart (`packages/logspy`)
  - `logspy-js` — JavaScript / TypeScript Web & Node (`sdks/js`)
  - `logspy-rn` — React Native (reserved; there is no React Native package yet)
  - `logspy-swift` — Swift for iOS, iPadOS & macOS (`sdks/swift`)
  - `logspy-android` — Kotlin for Android (`sdks/android`)
  - `logspy-python` — Python (`sdks/python`)
  - `logspy-go` — Go (`sdks/go`)
  - `logspy-dotnet` — .NET / C# (`sdks/dotnet`)
- `version` is the shared semantic version with any pre-release part, for example `1.2.0` or `1.3.0-beta.1`.

Examples: `android/14 logspy/1.2.0`, `ipados/18.0 logspy-swift/1.2.0`, `web/0 logspy-js/1.2.0`.

Clients that use a suffixed SDK identifier (`logspy-*`) are treated as remote-control capable from their first release. Native SDKs (`logspy`, `logspy-swift`, `logspy-android`, `logspy-rn`, `logspy-python`, `logspy-go`, `logspy-dotnet`) expose `AppStorage` and `/` commands in the panel; `logspy-js` exposes browser storage and the Page tab. So far it sends `localStorage` only.

## 7. Requests the device answers

The panel sends these as `message` frames addressed to the device.

| Request `type` | Answer |
| -------------- | ------ |
| `debugger-online` | The history flush ([section 5](#5-history-flush)). `data.latestId` names the last message the panel already has. |
| `refresh`, `data: "system"` | A `system` message. |
| `refresh`, `data: "AppStorage"` (also `asyncStorage`, `mpStorage`) | A `storage` message. Only if the app allows storage capture, and not while tracking is off or the app has paused. |
| `atom-detail` | The children of an expandable value, as `atom-detail-{id}`. |
| `atom-getter` | A `null` atom as `atom-getter-{id}`. LOGSPY has no getters. |
| `debug`, text starting with `/` | A command. One `console` message to the sender, `info` or `error`. See [Commands](remote-control.md#commands). |
| `debug`, `console.clear()` | No answer. The panel sends it when it clears its own list. |
| `debug`, any other text | One `warn` console line: Dart cannot run code sent from the panel. |
| `database-pagination` | Not supported. No answer. |

Types that start with `atom-detail-` or `atom-getter-` are also accepted as requests. Any other type is ignored.

## 8. Messages the device sends

| `type` | Payload | Notes |
| ------ | ------- | ----- |
| `client-info` | `{ sdk: "logspy" \| "logspy-js" \| "logspy-rn" \| "logspy-swift" \| "logspy-android" \| "logspy-python" \| "logspy-go" \| "logspy-dotnet", isDevTools: false, ua: deviceName, plugins: string[] }` | Sent when the debugger joins, not kept in the history. `plugins` has `ConsolePlugin`, `NetworkPlugin`, `SystemPlugin` and `StoragePlugin`. Network and storage appear only when captured. |
| `system` | `{ system: { ua, platform, details }, features: {} }` | `details` groups device, OS, app and screen facts. |
| `console` | `{ logType, logs: Atom[], time, url }` | `logType` is `log`, `info`, `warn`, `error` or `debug`. `time` is milliseconds since the epoch. `url` is the current route. Console messages also carry an `id`. |
| `network` | One `RequestItem` for each state change | See below. |
| `storage` | `{ type: "AppStorage", action: "get", data: [{ name, value }] }` | SharedPreferences values, sorted by key. Keys that start with `logspy.` are left out. |

### Navigation

Route changes are sent as a `console` message with `logType: "debug"` and one string atom. The string is a marker, joined by the character U+001F:

```text
[ROUTE] <operation> <kind> <name> <address> <empty> <time in ms>
```

`operation` is `push`, `pop`, `replace` or `remove`. `kind` is `page`, `dialog` or `sheet`. A tab that was opened before and comes on display again is a `replace`, with the page that comes on display. The panel's Routing tab reads these markers.

### Network

`RequestItem` has the same fields as the JS SDK:

- `id`, `method`, `url`, `requestType`
- `requestHeader`, `requestPayload`, `postData`, `withCredentials`
- `status`, `statusText`, `readyState`
- `response`, `responseReason`, `responseType`, `responseHeader`
- `startTime`, `endTime`, `costTime`, `lastEventId`

Rules:

- Headers are `[name, value]` pairs. Secret values in headers, bodies and URLs are replaced by `<redacted>` before sending.
- `requestPayload` is the body as text. A multipart form is a list of `[name, value]` pairs, with `(file name="me.png" size=3)` as the value of a file. `postData` has the same form as lines of text.
- A request body that was not kept is a note such as `(binary, 3 B)`, `(stream)` or `(text, 3.0 MB, over the limit)`.
- `readyState` goes 1 (opened), 2 (headers received), 4 (done).
- A request that failed has `status` 0, and `responseReason` holds the error. This is also so when the server had begun to answer. The reason then ends with that answer, such as `(after 200 OK)`.
- Of a text body over `maxBodyBytes` (2,097,152 by default) only the start is sent, up to `bodyPreviewBytes` (204,800). `requestTruncated` or `responseTruncated` then holds `{ "kept": <bytes>, "total": <bytes or null> }`; the fields are absent otherwise. A cut response also has a `responseReason` such as `First 200 KB of 8.4 MB`.
- A binary or media response over the limit, or any response when nothing of it can be kept, is sent with `responseReason: "Exceed maximum limit"` and no body.
- On every connect the device asks `GET /api/v1/settings?project=<name>`, without a password, for `data: { version, settings }`. A server without it is asked for `GET /api/v1/privacy-policy` (`data: { version, headers, keys, patterns, maxBodyBytes }`) instead; a server with neither changes nothing.
- When the app stops reading a response, the row is done, with the part that was read and `responseReason: "The app stopped reading the response"`.
- The same `id` is sent again for each state change. The panel updates the row.

### WebSocket

A wrapped WebSocket is one network row with `requestType: "websocket"`. Each message sends the row again with:

- `status`: 200 while messages pass, 400 after an error, and the close code at the end
- `response`: `{ type: "send" | "receive", data, timestamp }`, or `null` when nothing new was sent or received
- `lastEventId`: the message's number, counted from 1

### Settings changed

After the settings are saved, the server sends a `broadcast` frame into the rooms whose devices get different settings. Its `content.data` is `{ "type": "settings", "data": { "version": N } }`. The device waits a random time under 2 s, asks `GET /api/v1/settings` again, and does so at most once per 2 s. Clients that do not know the type ignore it.

## 9. Atoms

A console line carries a list of atoms. Each atom has an `id` and a `type`.

| Value | Atom |
| ----- | ---- |
| `null` | `{ type: "null", value: null }` |
| `bool` | `{ type: "boolean", value }` |
| `int`, `double` | `{ type: "number", value }`. `NaN` and infinity are sent as strings. |
| `BigInt` | `{ type: "bigint", value: "123n" }` |
| `String`, enum | `{ type: "string", value }` |
| `Error`, `Exception` | `{ type: "error", value: "text and stack" }` |
| Map, Iterable, or an object with `toJson` | `{ type: "atom", __atomId: id, value: preview }` |
| Anything else | `{ type: "string", value: toString() }` |

An expandable atom is sent as a one-line preview such as `{a: 1, b: "x", …}` or `(3) [1, 2, 3]`. The device keeps the value. When the user expands it, the panel sends `atom-detail` with the atom id, and the device answers with the children, each one an atom. A map or list shows up to 500 children. The device remembers the last 5,000 expandable values. After that, the answer is an empty object.

## 10. Recordings

Recordings do not use the socket. See [Recordings](recordings.md) for `POST /api/v1/log/upload`.

## Reports

While `reports.errors` or `reports.requests` is on for its project, a device posts events to `POST /api/v1/reports/events`, without a login. The server reads the body as JSON whatever the content type; the Flutter SDK sends it as plain text, so a web app needs no preflight.

```json
{"v": 1, "project": "shop",
 "sdk": {"name": "logspy-flutter", "version": "<version>"},
 "app": {"name": "Shop", "version": "2.4.1", "build": "87"},
 "device": {"id": "<room address>", "name": "Pixel 9", "os": "Android", "osVersion": "16"},
 "user": "demo-1042",
 "events": [{"id": "<uuid>", "time": 1766650000000, "count": 1, "kind": "request",
   "source": "api", "type": "HttpError", "message": "503 Service Unavailable",
   "route": "/checkout",
   "request": {"method": "POST", "url": "https://api.test/pay", "status": 503,
               "statusText": "Service Unavailable", "durationMs": 812},
   "crumbs": [{"time": 1766649999000, "kind": "route", "level": "info", "text": "push page /checkout"}]}]}
```

- `v`, `project` and `events` are required. `user` is optional.
- `kind` is `error` (with `type` or `message`, and `stack` when known) or `request` (status 0 for no answer, or 500 and above).
- Events may also include `tags` (up to 20 string key/value pairs) and `screenshot` (`data:image/png|jpeg|webp;base64,...`, max 1 MB).
- The same event `id` sent twice counts once.

### Sentry wire protocol

The server also implements a clean-room subset of Sentry's HTTP ingestion protocol so official Sentry SDKs work out of the box:

- `POST /api/:project/envelope/` — NDJSON envelope (`event` items ingested; `session`, `client_report`, `transaction`, `attachment`, `check_in` acknowledged without error).
- `POST /api/:project/store/` — single JSON event payload.
- Supports `Content-Encoding: gzip` and `deflate`.
- When `LOGSPY_INGEST_KEY` / `LOGSPY_INGEST_KEYS` is enabled, the key is checked against `X-Sentry-Auth` (`sentry_key=...`), `?sentry_key=`, or HTTP Basic username.
- Returns `200 {"id": "<event_id>"}`.
- At most 256 KB and 20 events. Longer texts are cut, not refused.
- The answer is `{"success": true, "data": {"accepted": n, "dropped": n}}`. After `403 REPORTS_OFF` drop what waits and do not send again until the settings change. After `429`, a `5xx` or no network, wait longer each time.

Older parts: a device with LOGSPY 1.2.0 or older ignores the `reports` settings and sends nothing. An older server has no `reports` settings, so a newer device sends nothing to it. A settings save without the `reports` group, as the 1.2.0 panel and command line make it, keeps the stored values. See [Reports](reports.md).

## A minimal client

1. `POST` room create. Read `data.address`.
2. Open the WebSocket. Wait for `connect`. Save `selfConnection`.
3. Send `updateRoomInfo`.
4. `ping` every 5 s of silence. Go offline after 10 s of nothing.
5. Broadcast `console` messages. Keep the last few thousand.
6. On `join` of a `Debugger`, send `client-info`. On `debugger-online`, flush your buffer.
