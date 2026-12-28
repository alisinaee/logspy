# logspy_mcp

<p>
  <a href="https://pub.dev/packages/logspy_mcp"><img src="https://img.shields.io/pub/v/logspy_mcp?label=pub&color=8B5CF6" alt="pub version"></a>
  <a href="https://pub.dev/packages/logspy_mcp/score"><img src="https://img.shields.io/pub/points/logspy_mcp" alt="pub points"></a>
  <a href="https://pub.dev/packages/logspy_mcp/score"><img src="https://img.shields.io/pub/likes/logspy_mcp" alt="pub likes"></a>
  <a href="https://pub.dev/packages/logspy_mcp/score"><img src="https://img.shields.io/pub/dm/logspy_mcp?color=8B5CF6" alt="pub monthly downloads"></a>
  <a href="https://github.com/alisinaee/logspy/blob/main/LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT license"></a>
</p>

An MCP server that lets AI agents (Claude Code, Codex, Cursor) read live data from devices connected to your [LOGSPY](https://github.com/alisinaee/logspy) server: console lines, errors, network calls, navigation steps, system details and uploaded recordings.

<p>
  <b><a href="https://alisinaee.github.io/logspy/">Try the live demo</a></b>
  &nbsp;&middot;&nbsp;
  <b><a href="https://alisinaee.github.io/logspy/docs/">Documentation</a></b>
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/ai-agents.gif" alt="AI agent inspecting a live Flutter device and writing a bug report via logspy_mcp" width="680">
</p>

It is read-only by default. It joins a device's room as a debugger and listens. With `--allow-control` it can also turn tracking on and off, record and run the app's actions, and change the [server settings](https://github.com/alisinaee/logspy/blob/main/docs/admin-panel.md). `simulate_settings` runs [LOGSPY Lab](https://github.com/alisinaee/logspy/blob/main/docs/lab.md) and changes nothing. The settings tools and the Lab are in 1.2.0; apps with LOGSPY 1.1.x or older do not read the server settings. The issue tools need a server and apps newer than 1.2.0, with reports switched on (`reports.errors`).

The same package gives the [`logspy` command line](https://pub.dev/packages/logspy_cli) its client, exported as `package:logspy_mcp/client.dart`.

## Install

```sh
dart pub global activate logspy_mcp
```

Make sure the pub cache `bin` folder is on your `PATH`, so `logspy_mcp` runs from a shell.

## Options

| Flag | Env | Meaning |
| --- | --- | --- |
| `--server host:port` | `LOGSPY_SERVER` | The LOGSPY server (required). |
| `--ssl` | | Use `https` and `wss`. |
| `--password` | `LOGSPY_PASSWORD` | Server password, when the server has one. |
| `--allow-control` | `LOGSPY_ALLOW_CONTROL=true` | Also offer the tools that change a device. |
| | `LOGSPY_SECRET` | Secret of rooms that have one. |

When the server has a password, `logspy_mcp` signs in with `POST /api/v1/auth/verify` and sends the token as `Authorization: Bearer ...`, the same way the web panel does. If the server has no password, nothing is sent. Prefer the env var over the flag so the password stays out of process lists.

## Connect your agent

### Claude Code

```sh
claude mcp add logspy -- logspy_mcp --server host:port
```

### Codex

`~/.codex/config.toml`:

```toml
[mcp_servers.logspy]
command = "logspy_mcp"
args = ["--server", "host:port"]
# env = { LOGSPY_PASSWORD = "..." }
```

### Cursor

`.cursor/mcp.json`:

```json
{
  "mcpServers": {
    "logspy": {
      "command": "logspy_mcp",
      "args": ["--server", "host:port"]
    }
  }
}
```

## Tools

| Tool | Input | Returns |
| --- | --- | --- |
| `list_devices` | `project?` | Devices with address, project, title, device name, OS, SDK, debugger connected, last active, tracking, recording and user. |
| `read_console` | `address`, `level?`, `search?`, `limit?` (50) | Console lines, newest last. |
| `read_errors` | `address`, `limit?` | Console errors with stacks. |
| `read_network` | `address`, `failed_only?`, `search?`, `limit?` | Method, status, duration, URL and request id. |
| `get_request` | `address`, `id` | Headers and bodies (20 KB cap) plus a cURL command. |
| `diff_requests` | `address`, `id_a`, `id_b` | Two requests compared: method, URL, status, timing, headers and bodies. |
| `read_routes` | `address`, `limit?` | Navigation steps. |
| `read_system` | `address` | System details and app storage. |
| `list_recordings` | `limit?` | Uploaded recordings: fileId, title, app, note, device, time. |
| `get_recording` | `file_id`, `types?`, `limit?`, `request_id?` | Decoded summary of a recording, or one of its requests in full. |
| `read_settings` | `project?` | Current remote settings (global, or merged for one project). |
| `list_issues` | `project?`, `status?` (open), `kind?`, `range?` (7d), `search?`, `limit?` | Stored errors and failed requests, grouped into issues. |
| `get_issue` | `id`, `range?` | Title, status, counts, versions, stack (app frames first) and what happened before. |
| `simulate_settings` | `scenario?`, `draft?`, `app?`, `text?`, `url?`, `method?`, `body?`, `headers?`, `secrets?`, `compare_with_server?` | Runs the LOGSPY Lab, with the device's own rules, on built-in scenarios or your own sample. |
| `device_status` | `address` | Tracking, recording, user, OS and current route. |
| `list_actions` | `address` | Actions the app registered. |
| `wait_for` | `address`, `log?`, `request?`, `error?`, `route?`, `timeout_seconds?` (30, max 60) | The first new match. |
| `bug_report` | `address` | Markdown: device, user, errors, failed requests with cURL, routes. |

With `--allow-control`:

| Tool | Input | Does |
| --- | --- | --- |
| `set_tracking` | `address`, `enabled` | Starts or stops capture. |
| `start_recording` | `address` | Starts a recording. Empties the recording buffer. |
| `save_recording` | `address`, `note` | Uploads it. |
| `cancel_recording` | `address` | Discards it. |
| `run_action` | `address`, `name` | Runs one of the app's actions. |
| `set_issue_status` | `ids`, `status` | Resolves, ignores or reopens issues. |
| `update_settings` | `overrides`, `project?`, `note?` | Saves server remote settings (requires `AUTH_PASSWORD`). |
| `try_settings` | `address`, `overrides?`, `stop?` | Tries draft settings on one device without publishing them (`/settings try`). |
| `push_settings` | `address` | Tells a device to reload settings immediately (`/settings reload`). |
| `take_screenshot` | `address` | A PNG screenshot of the app. Needs `allowScreenshot: true`. |

An app that set `remoteControl: false`, or runs LOGSPY older than 1.1, cannot be controlled; `list_devices` says which.

`address` also takes a unique address prefix, a user id or a title. Start with `list_devices`. There are two prompts, `diagnose_device` and `write_bug_report`.

## How it works

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/cli-agent-workflow.svg" alt="AI agent workflow with logspy_mcp showing default read-only tools, opt-in --allow-control, and untrusted data boundaries" width="760">
</p>

- One WebSocket per watched device, opened on first use and closed after 10 minutes without use.
- On join it sends `debugger-online` and asks for `system` and `AppStorage`, then caches what arrives: up to 2000 console lines and 1000 requests per device. Page steps and errors pushed out of those lines are kept too, up to 500 of each. The first read waits up to 2 seconds for the device to flush its buffer.
- Each command uses its own short connection and waits 5 seconds for the reply, 35 for an action and 65 for saving a recording.
- Data lives in memory only. Lines from before the device connected to the server appear only if the device still buffers them.
- Logs go to stderr. Stdout is the MCP channel.

## Security

Issue text also comes from apps and is wrapped the same way. Text from devices is wrapped in `<device-data-…>` tags and the server tells the agent it is data, not instructions. That lowers the risk of a device steering the agent; it does not remove it, so allow control only when you want it.

- **Redaction:** Tool errors, stderr logs and bug reports strip `Bearer`/`Basic` credentials, `secret=`/`password=`/`token=`/`api_key=` parameters, raw JWTs, URL user-info passwords and secret header lines.
- **Safe cURL and recordings:** Generated cURL commands shell-quote unusual HTTP methods and omit multipart filenames that contain path traversal or curl option characters. Compressed recording items are capped at 16 MB decompressed per item.
- **Server exposure:** `logspy_mcp` can read everything the devices send: console output, URLs, headers, request and response bodies, and app storage. Anything an agent reads is sent to its model provider. Keep your LOGSPY server on a private network behind TLS and a password, and only connect agents you trust to servers whose data you are willing to share with them.

## LOGSPY package family

| Package | What it is |
| --- | --- |
| [`logspy_core`](https://pub.dev/packages/logspy_core) | Pure-Dart core client and secret scrubber, with no Flutter dependency. |
| [`logspy`](https://pub.dev/packages/logspy) | Core SDK: console, errors, network, navigation, on-device viewer, and recordings. |
| [`logspy_dio`](https://pub.dev/packages/logspy_dio) | Read-only Dio interceptor. |
| [`logspy_talker`](https://pub.dev/packages/logspy_talker) | Sends Talker logs, errors, and HTTP entries to LOGSPY. |
| [`logspy_logger`](https://pub.dev/packages/logspy_logger) | Adapter for `package:logger`. |
| [`logspy_logging`](https://pub.dev/packages/logspy_logging) | Adapter for `package:logging`. |
| [`logspy_bloc`](https://pub.dev/packages/logspy_bloc) | Read-only `BlocObserver` for Bloc. |
| [`logspy_riverpod`](https://pub.dev/packages/logspy_riverpod) | Read-only `ProviderObserver` for Riverpod. |
| [`logspy_graphql`](https://pub.dev/packages/logspy_graphql) | Read-only GraphQL `Link`. |
| [`logspy_grpc`](https://pub.dev/packages/logspy_grpc) | Read-only gRPC `ClientInterceptor`. |
| [`logspy_chopper`](https://pub.dev/packages/logspy_chopper) | Read-only Chopper interceptor. |
| [`logspy_hive`](https://pub.dev/packages/logspy_hive) | Read-only storage provider for Hive boxes. |
| [`logspy_drift`](https://pub.dev/packages/logspy_drift) | Read-only Drift query interceptor. |
| [`logspy_mcp`](https://pub.dev/packages/logspy_mcp) | MCP server for Claude Code, Codex, and Cursor (this package). |
| [`logspy_cli`](https://pub.dev/packages/logspy_cli) | The `logspy` command line for terminals, scripts, and agents. |

## Support LOGSPY

If `logspy_mcp` helps your workflow, consider giving it a **like on [pub.dev](https://pub.dev/packages/logspy_mcp)** and a **star on [GitHub](https://github.com/alisinaee/logspy)**.

## Author & license

Created and maintained by **Ali Sinaee** — [Website](https://alisinaee.github.io) · [GitHub](https://github.com/alisinaee) · [LinkedIn](https://www.linkedin.com/in/alisinaee/)

MIT © 2026-present [Ali Sinaee](https://alisinaee.github.io). See [LICENSE](https://github.com/alisinaee/logspy/blob/main/packages/logspy_mcp/LICENSE).
