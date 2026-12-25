# LOGSPY server

The LOGSPY server receives logs from apps that use the [LOGSPY Flutter SDK](https://github.com/alisinaee/logspy) and shows them in a web panel. It is one container: a Go backend and a React panel on the same port. You can watch a device live, or open the recordings that testers uploaded.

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

## Privacy & limits

The **Privacy** page of the panel adds rules on top of what each app already hides: more header names and field names, built-in patterns, and a smaller largest body to record. The rules can only make a device stricter. Devices whose SDK supports them fetch the rules each time they connect; the page shows which online devices have them.

Changing the rules needs a panel password. Without one the page is read only.

| Request | Password | Meaning |
| --- | --- | --- |
| `GET /api/v1/privacy-policy` | no | The saved rules. `version` 0 means never saved. |
| `PUT /api/v1/privacy-policy` | yes (`Authorization: Bearer <token>`) | Replaces them. Send `version`, `headers`, `keys`, `patterns`, `maxBodyBytes`. |

The token is the one `POST /api/v1/auth/verify` returns. `PUT` answers `409 VERSION_CONFLICT` when `version` is not the saved one, `400 INVALID_POLICY` for invalid input, and `403 PASSWORD_REQUIRED` when the server has no password.

Because `GET` needs no password, anyone who can reach the server can read the names in the rules. Do not put secret values there.

The rules are kept in `/app/data/privacy-policy.json`, so mount `/app/data` to keep them. A folder mounted from the host must be writable by user id 10001. If the file is damaged, `GET` answers `500` instead of an empty policy; fix or delete the file.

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

MIT. See [LICENSE](LICENSE). The panel and server are derived from code by Blucas, whose copyright line is kept there.
