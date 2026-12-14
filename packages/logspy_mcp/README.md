# logspy_mcp

An MCP server that lets AI agents (Claude Code, Codex, Cursor) read live data from devices connected to your LOGSPY server (a stock PageSpy server works too): console lines, errors, network calls, navigation steps, system details and uploaded recordings.

It is read-only. It joins a device's room as a debugger, listens, and never sends `debug` or anything else that changes the device.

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
| `list_devices` | `project?` | Devices with address, project, title, device name, OS, SDK, debugger connected, last active. |
| `read_console` | `address`, `level?`, `search?`, `limit?` (50) | Console lines, newest last. |
| `read_errors` | `address`, `limit?` | Console errors with stacks. |
| `read_network` | `address`, `failed_only?`, `search?`, `limit?` | Method, status, duration, URL and request id. |
| `get_request` | `address`, `id` | Headers and bodies (20 KB cap) plus a cURL command. |
| `read_routes` | `address`, `limit?` | Navigation steps. |
| `read_system` | `address` | System details and app storage. |
| `list_recordings` | `limit?` | Uploaded recordings: fileId, title, note, device, time. |
| `get_recording` | `file_id`, `types?`, `limit?` | Decoded summary of a recording. |

Start with `list_devices` to get the `address` the other tools take.

## How it works

- One WebSocket per watched device, opened on first use and closed after 10 minutes without use.
- On join it sends `debugger-online` and asks for `system` and `AppStorage`, then caches what arrives: up to 2000 console lines and 1000 requests per device. The first read waits up to 2 seconds for the device to flush its buffer.
- Data lives in memory only. Lines from before the device connected to the server appear only if the device still buffers them.
- Logs go to stderr. Stdout is the MCP channel.

## Security

`logspy_mcp` can read everything the devices send: console output, URLs, headers, request and response bodies, tokens in them, and app storage. Anything an agent reads is sent to its model provider. Keep your LOGSPY server on a private network, set a password, and only connect agents you trust to servers whose data you are willing to share with them.
