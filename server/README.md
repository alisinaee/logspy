# LOGSPY server

The LOGSPY server receives logs from apps that use the [LOGSPY Flutter SDK](https://github.com/alisinaee/logspy) and shows them in a web panel. It is one program: a Go backend and a React panel on the same port, with or without Docker. You can watch a device live, or open the recordings that testers uploaded.

## Run without Docker

```bash
dart pub global activate logspy_cli
logspy server run
```

This needs a `logspy_cli` newer than 1.3.0. It downloads the right program from the [server releases](https://github.com/alisinaee/logspy/releases), checks it and keeps its data in `~/.config/logspy/server`. See [Run a server](../docs/cli.md#run-a-server).

By hand: download the file for your system and `SHA256SUMS.txt`, compare the checksum, and start the file in an empty folder. It writes `config.json`, `data/` and `log/` there. Below, `/app` stands for that folder.

## Run with Docker

```bash
docker run -d -p 6752:6752 ghcr.io/alisinaee/logspy-server:latest
```

Open http://localhost:6752.

To keep your data when the container is replaced, mount the log and database folders:

```bash
docker run -d -p 6752:6752 \
  -v logspy-log:/app/log \
  -v logspy-data:/app/data \
  ghcr.io/alisinaee/logspy-server:latest
```

The server runs as user `10001`. Volumes from older images belonged to root; the container hands them over when it starts.

## Password and config

By default there is no password. Anyone who can reach the port can open the panel, so set one before you expose the server.

```bash
docker run -d -p 6752:6752 -e AUTH_PASSWORD=choose-a-password ghcr.io/alisinaee/logspy-server:latest
```

| Variable | Meaning | Default |
| --- | --- | --- |
| `AUTH_PASSWORD` | Panel password. The login page appears once it is set. | none (open) |
| `JWT_SECRET` | Secret used to sign login tokens. | random on each start |
| `JWT_EXPIRATION_HOURS` | How long a login lasts. | 24 |
| `LOGSPY_INGEST_KEY` | Key that apps must send (`X-LogSpy-Key`) to read settings and post reports. | none (no key) |
| `LOGSPY_INGEST_KEYS` | A key per project: `app-a=key1,app-b=key2`. It wins over `LOGSPY_INGEST_KEY`. | none |
| `TRUST_PROXY` | Proxies whose `X-Forwarded-For` and `X-Real-IP` set the caller address for rate limits: IPs or CIDRs with commas, or `true` for any. | off |
| `LOGSPY_USERS` | `user:password:role` entries with commas. For now it only sets `multiUserEnabled`; these users cannot sign in. | none |
| `RECORDINGS_KEEP_DAYS` | When an admin prunes recordings, delete the ones older than this. | 0 (no age limit; 30 if both limits are unset) |
| `RECORDINGS_MAX_MB` | When an admin prunes recordings, delete the oldest until the total fits. | 0 (no size limit) |

Set `JWT_SECRET` if you want logins to survive a restart.

Other settings (log retention, storage limits, S3 storage, MySQL) are read from `config.json` in `/app`. A file with only the port is created on first start. Mount your own to change it:

```bash
docker run -d -p 6752:6752 -v "$PWD/config.json:/app/config.json" ghcr.io/alisinaee/logspy-server:latest
```

```json
{
  "port": "6752",
  "maxLogLifeTimeOfHour": 168,
  "maxLogFileSizeOfMB": 10240,
  "authConfig": { "password": "choose-a-password" }
}
```

The server writes to `config.json` when you set a password through the environment, so user `10001` must be able to read and write a mounted file: `sudo chown 10001 config.json`. The container does not change the owner of that file itself.

## Admin Panel, Lab and Privacy

The panel has **Overview**, **Issues**, **Releases**, **Devices**, **Recordings**, **Settings** and **Lab** — with **Light / System / Dark** themes, a global **Project Switcher**, a **`⌘K` Command Palette**, and grouped Settings sub-navigation. See [Admin Panel](../docs/admin-panel.md).

The **Settings** page (`/#/settings`) changes what connected apps capture, hide and show: extra redaction rules and body limits, capture switches, ignored URLs, tracking, the floating button, tabs, theme and texts, with project overrides, history and rollback. What an app's own code limits, the page cannot open. The **Lab** page (`/#/lab`) shows what a device would send under a draft, on 13 built-in scenarios or your own sample, and can try the draft on one connected device. Both are described in [Admin Panel](../docs/admin-panel.md) and [LOGSPY Lab](../docs/lab.md).

The old Privacy page is now the Privacy tab of Settings, and `/api/v1/privacy-policy` stays for the privacy values.

Changing or rolling back settings needs a panel password (`AUTH_PASSWORD`). Without one, write endpoints answer `403 PASSWORD_REQUIRED` and the pages stay read-only.

| Request | Password | Meaning |
| --- | --- | --- |
| `GET /api/v1/settings?project=<name>` | no | `version` and the settings that project gets (global with its override merged in). Nothing else. `version` 0 means never saved. |
| `GET /api/v1/settings` | yes, when a password is set | Global settings, every project override, the note and the history count. |
| `PUT /api/v1/settings` | yes (`Authorization: Bearer <token>`) | Saves global settings and project overrides. Send `version`, `note`, `settings` (six groups; `reports` may be left out and then keeps its values) and `projects` (`{}` for none; a project may leave groups out). |
| `GET /api/v1/settings/history` | yes (`Authorization: Bearer <token>`) | Saved revisions (up to 25, newest first). |
| `POST /api/v1/settings/rollback` | yes (`Authorization: Bearer <token>`) | Restores `targetVersion`. Send `version`, `targetVersion`, `note`. |
| `GET /api/v1/privacy-policy` | no | Privacy subset of the current settings. |
| `PUT /api/v1/privacy-policy` | yes (`Authorization: Bearer <token>`) | Updates the privacy subset. Send `version`, `headers`, `keys`, `patterns`, `maxBodyBytes`. |

The token is the one `POST /api/v1/auth/verify` returns. A server 1.5.1 or newer also accepts an [API token](../docs/admin-panel.md#use-a-token) made in the panel, within its scopes and role. Writes answer `409 VERSION_CONFLICT` when `version` is stale, `400 INVALID_SETTINGS` (or `INVALID_POLICY`) for invalid input, `404 VERSION_NOT_FOUND` on rollback to a missing revision, and `403 PASSWORD_REQUIRED` when no password is set.

A save is refused, naming the key, when it has an unknown field or text name, or when global and project lists together are longer than a device keeps.

After a save or rollback the server sends `{"type":"settings","data":{"version":N}}` as a broadcast into the connected rooms: all of them when the global settings changed, otherwise those of the changed projects. Devices then read the settings again.

Because the project view needs no password, anyone who can reach the server can read settings values. Do not put secrets there. Without a password on the server, the other `GET` requests are open as well.

Settings and history are kept in `/app/data/settings.json` and `/app/data/settings-history.json` (plus `/app/data/privacy-policy.json` for legacy sync), so mount `/app/data` to keep them. A folder mounted from the host must be writable by user id 10001. A save answers `200` once `settings.json` is replaced; a history or policy copy that cannot be written after that is only logged. If a file is damaged, `GET` answers `500` instead of returning defaults; fix or delete the file.

## Reports

**Overview**, **Issues** and **Releases** show errors and failed requests sent by apps (or by official Sentry SDKs). Reports are off until an admin switches them on, and need apps with a LOGSPY newer than 1.2.0 (or any Sentry SDK pointed at the server). See [Reports](../docs/reports.md).

- Stored in `data/reports.db` (`/app/data` in Docker), so mount that volume.
- `REPORTS_KEEP_DAYS`: how long they are kept, 1 to 365, default 30. At most 100 events an issue, 20,000 events and 5,000 issues in all.
- **Releases & version-aware resolution:** `GET /api/v1/reports/releases` aggregates crash volume per version, and resolving in the current version prevents late events from older builds from reopening fixed issues.
- **Structured search, tags & issue merging:** filter with `is:regressed`, `kind:`, `os:`, `version:`, `user:`, and `tag:k:v`; merge duplicate issues via `POST /api/v1/reports/issues/merge`.
- **Alerts & auto-screenshots:** Slack, Discord, Telegram, and HMAC-signed webhooks support `issue.threshold` spike alerts; `reports.autoScreenshot` captures screenshots on issues.
- **Sentry SDK drop-in ingest:** `POST /api/:project/envelope/` and `POST /api/:project/store/` accept gzip/deflate payloads authenticated via `X-Sentry-Auth` / `sentry_key` when `LOGSPY_INGEST_KEY` or `LOGSPY_INGEST_KEYS` is set.
- `POST /api/v1/reports/events` takes posts without a login, 600 a minute from one address. Keep the server private and set `AUTH_PASSWORD`; without it anyone can read and delete issues.

## Production security

- Run the container behind TLS (`https`/`wss`) and a VPN or reverse-proxy authentication; do not expose port `6752` directly to the public internet without a password and TLS.
- Set both `AUTH_PASSWORD` and a random `JWT_SECRET`, and restrict `corsConfig.allowOrigins` in `config.json` to your own app origins.
- The Docker image runs the server as a non-root user (`logspy`) on a pinned Alpine base. Only the start script runs as root, to hand over older volumes. To avoid that too, add `--user 10001` once the volumes belong to that user. Recordings load only from the server's own API origin (by `fileId`), the page preview runs no scripts, frames or plugins (it does load the styles, images and fonts of the page), and copied cURL commands quote unusual HTTP methods and reject unsafe multipart filenames.

## Build from source

You need Node 20, Yarn 1 and Docker.

```bash
cd server
yarn install
yarn build:client
cd ..
docker build -t logspy-server server
docker run -d -p 6752:6752 logspy-server
```

Other scripts: `yarn start:client` (panel dev server), `yarn typecheck`, `yarn lint`, `yarn test`. When the panel dev server runs against a server on another address, set `VITE_API_BASE`, for example `VITE_API_BASE=localhost:6752 yarn start:client`.

## Ports

| Port | Use |
| --- | --- |
| 6752 | Panel, HTTP API and WebSocket |

Change the port with `"port"` in `config.json`, or map another host port, for example `-p 8080:6752`.

## License

MIT. See [LICENSE](https://github.com/alisinaee/logspy/blob/main/server/LICENSE). The panel and server are derived from code by Blucas, whose copyright line is kept there.
