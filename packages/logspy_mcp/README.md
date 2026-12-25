# logspy_mcp

An MCP server that lets AI agents (Claude Code, Codex, Cursor) read live data from devices connected to your LOGSPY server: console lines, errors, network calls, navigation steps, system details and uploaded recordings.

It is read-only by default. It joins a device's room as a debugger and listens. With `--allow-control` it can also turn tracking on and off, record and run the app's actions.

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
| `read_routes` | `address`, `limit?` | Navigation steps. |
| `read_system` | `address` | System details and app storage. |
| `list_recordings` | `limit?` | Uploaded recordings: fileId, title, note, device, time. |
| `get_recording` | `file_id`, `types?`, `limit?`, `request_id?` | Decoded summary of a recording, or one of its requests in full. |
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

An app that set `remoteControl: false`, or runs LOGSPY older than 1.1, cannot be controlled; `list_devices` says which.

`address` also takes a unique address prefix, a user id or a title. Start with `list_devices`. There are two prompts, `diagnose_device` and `write_bug_report`.

## How it works

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/cli-agent-workflow.svg" alt="AI agent workflow with logspy_mcp showing default read-only tools, opt-in --allow-control, and untrusted data boundaries" width="760">
</p>

- One WebSocket per watched device, opened on first use and closed after 10 minutes without use.
- On join it sends `debugger-online` and asks for `system` and `AppStorage`, then caches what arrives: up to 2000 console lines and 1000 requests per device. The first read waits up to 2 seconds for the device to flush its buffer.
- Each command uses its own short connection and waits 5 seconds for the reply, 35 for an action and 65 for saving a recording.
- Data lives in memory only. Lines from before the device connected to the server appear only if the device still buffers them.
- Logs go to stderr. Stdout is the MCP channel.

## Security

Text from devices is wrapped in `<device-data-…>` tags and the server tells the agent it is data, not instructions. That lowers the risk of a device steering the agent; it does not remove it, so allow control only when you want it.

`logspy_mcp` can read everything the devices send: console output, URLs, headers, request and response bodies, tokens in them, and app storage. Anything an agent reads is sent to its model provider. Keep your LOGSPY server on a private network, set a password, and only connect agents you trust to servers whose data you are willing to share with them.

## Author & license

Created and maintained by **Ali Sinaee** — [Website](https://alisinaee.github.io) · [GitHub](https://github.com/alisinaee) · [LinkedIn](https://www.linkedin.com/in/alisinaee/)

MIT © 2026-present [Ali Sinaee](https://alisinaee.github.io). See [LICENSE](https://github.com/alisinaee/logspy/blob/main/packages/logspy_mcp/LICENSE).
