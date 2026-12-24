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

The server writes to `config.json` when you set a password through the environment, so a mounted file must be writable.

## Production security

- Run the container behind TLS (`https`/`wss`) and a VPN or reverse-proxy authentication; do not expose port `6752` directly to the public internet without a password and TLS.
- Set both `AUTH_PASSWORD` and a random `JWT_SECRET`, and restrict `corsConfig.allowOrigins` in `config.json` to your own app origins.
- The Docker image runs as a non-root user (`logspy`) on a pinned Alpine base. Recordings load only from the server's own API origin (by `fileId`), the page preview iframe enforces a strict CSP, and copied cURL commands quote unusual HTTP methods and reject unsafe multipart filenames.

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
