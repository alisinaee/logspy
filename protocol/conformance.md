# Wire Protocol v1 Conformance Checklist

Every official or community LOGSPY SDK **must** satisfy this checklist before publishing a release. Reference behavior is documented in [../docs/protocol.md](../docs/protocol.md).

## 1. Identity & Safety
- [ ] Disabled by default: when `enabled` is `false` (or `server` is empty), install zero hooks, open zero sockets, and allocate no buffers.
- [ ] Never throw into the host application; swallow transport, serialization, and hook failures safely.
- [ ] Room name follows `{os}/{osVersion} {sdk}/{version}`:
  - `os`: `android` | `ios` | `ipados` | `macos` | `windows` | `linux` | `web`
  - `sdk`: `logspy` | `logspy-js` | `logspy-rn` | `logspy-swift` | `logspy-android` | `logspy-python` | `logspy-go` | `logspy-dotnet`
- [ ] `client-info` message sends the matching `sdk` identifier, `isDevTools: false`, `ua: deviceName`, and active `plugins[]`.

## 2. Connection Lifecycle
- [ ] Create room via `POST {http}{api}/api/v1/room/create?name={deviceName}&group={project}&title={title}` with body `{ "useSecret": bool, "secret": string }`.
- [ ] Join room via `GET {ws}{api}/api/v1/ws/room/join?address=...&name=client:{randomId}&userId=Client&forceCreate=true&useSecret=...&secret=...`.
- [ ] Send `updateRoomInfo` immediately after `connect` and whenever tags change.
- [ ] Reconnect backoff: start at `2s`, multiply by `1.5`, cap at `30s`, reset on successful `connect`.
- [ ] Heartbeat: send `{ "type": "ping", "content": null }` after `5s` of silence; treat any incoming frame as liveness; close/reconnect after `10s` without incoming frames.
- [ ] If room creation failed, create a new room next attempt; if only the socket failed, keep the room id.

## 3. History Buffer & Replay
- [ ] Keep up to `5,000` broadcast messages (~`24 MB` cap). Optionally retain up to `500` extra route/error messages (~`4 MB`).
- [ ] Do **not** store transient messages (`client-info`) in the history buffer.
- [ ] On `debugger-online` with `data.latestId`, flush all buffered messages after `latestId` as `message` frames addressed to the requesting debugger. If `latestId` is empty or unknown, flush the full buffer.

## 4. Payloads & Atoms
- [ ] `console`: `{ logType: "debug"|"log"|"info"|"warn"|"error", logs: Atom[], time: epochMs, url: route }`.
- [ ] `network`: `RequestItem` updates keyed by the same `id` across `readyState` `1`, `2`, `4`. Headers are `[name, value]` tuples.
- [ ] `websocket`: `requestType: "websocket"` with `status` (`200`, `400`, or close code), `response: { type: "send"|"receive", data, timestamp } | null`, and `lastEventId` starting at `1`.
- [ ] `storage`: `AppStorage` for native SDKs (`logspy`, `logspy-swift`, `logspy-android`, `logspy-rn`, `logspy-python`, `logspy-go`, `logspy-dotnet`); browser storage (`localStorage`, `sessionStorage`, `cookie`, `indexedDB`) for `logspy-js`.
- [ ] `system`: `{ system: { ua, platform, details }, features: {} }`.
- [ ] Route marker: `console` message with `logType: "debug"` and one string atom joined by `U+001F`: `[ROUTE]\x1f<op>\x1f<kind>\x1f<name>\x1f<address>\x1f\x1f<timeMs>`.
- [ ] Atoms encode `null`, `boolean`, `number` (`NaN`/`Infinity` as strings), `bigint`, `string`, `error`, and expandable `atom` (`__atomId`, preview). Keep last `5,000` expandable values and return up to `500` children on `atom-detail`.

## 5. Redaction & Privacy
- [ ] Redact sensitive values **on the device** before buffering or sending.
- [ ] Default redacted headers (case-insensitive): `authorization`, `proxy-authorization`, `cookie`, `set-cookie`, `x-api-key`, `x-auth-token`, `x-access-token`, `x-csrf-token`, `x-xsrf-token`, `x-session-token`, `x-session-id`, `x-logspy-key`.
- [ ] Default redacted body keys & query params (normalized, ignoring `_`/`-`/case): `password`, `passwd`, `pwd`, `new_password`, `old_password`, `current_password`, `confirm_password`, `secret`, `client_secret`, `client_assertion`, `private_key`, `authorization`, `cookie`, `set_cookie`, `jwt`, `bearer_token`, `access_token`, `refresh_token`, `id_token`, `auth_token`, `session_id`, `session_token`, `csrf_token`, `xsrf_token`, `token`, `api_key`, `apikey`, `otp`, `pin`, `cvv`, `cvv2`.
- [ ] Hide secrets in free text too: log lines, errors, routes, URLs (also relative), storage and traits. Pass `packages/logspy/test/format/vectors.json`, and `vectors_parts.json` where a log call has several parts.
- [ ] Enforce `maxBodyBytes` (default `2 MB`). Replace oversized or binary bodies cleanly rather than overflowing memory.

## 6. Remote Control & Recordings
- [ ] When `remoteControl` is enabled, include `tracking` (`"on"` | `"off"`), `recording` (epoch ms when active), and `actions` (JSON array, max 20) in room tags.
- [ ] When `remoteControl` is `false`, omit `tracking`, `recording`, and `actions`.
- [ ] Answer `debug` messages starting with `/` as commands (`info` or `error` console reply); silently ignore `console.clear()`.
- [ ] Upload recordings via `POST /api/v1/log/upload` (see [../docs/recordings.md](../docs/recordings.md)).
