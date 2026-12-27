# AI agents

A coding agent can add LOGSPY to an app, read what the app is doing, wait for a bug, and write the report. With your permission it can also turn tracking on, record, and run the app's actions.

![CLI and AI coding agent workflow with logspy_mcp, three Agent Skills, default read-only tools, and opt-in --allow-control](assets/cli-agent-workflow.svg)

## Set it up

In your project's folder:

```bash
dart pub global activate logspy_cli
logspy use 192.168.1.20:6752
logspy agent install                   # or: logspy agent install claude codex cursor
```

This adds the LOGSPY tools and three skills for Claude Code, Codex or Cursor. It shows every file first and asks. Restart the agent, then say what you want:

- "Add LOGSPY to this app."
- "The tester's phone shows a red screen. Find out why."
- "Wait for the next failed request on u_82 and write a bug report."

## Read-only, unless you allow more

By default an agent can only read. To let it turn tracking on and off, record, and run the app's actions, say so when you set it up:

```bash
logspy agent install --allow-control
```

The tools that change something are then marked as such, so your agent can ask you before it uses one. An app can also refuse: with `remoteControl: false` nothing can change it.

## Skills

Three [Agent Skills](https://github.com/alisinaee/logspy/tree/main/skills) live in the repo:

| Skill | Use |
| ----- | --- |
| `logspy-setup` | Adds LOGSPY to a Flutter app: packages, `main.dart`, platform files, Dio, http, Talker and Sentry wiring, then checks the result with `logspy:doctor`. |
| `logspy-debug` | Finds the cause of a bug on a running device through the MCP tools, and writes a short diagnosis. |
| `logspy-cli` | Does the same with the `logspy` command, for agents that have a shell and no MCP tools. |

`logspy agent install` adds them. You can also run `npx skills add alisinaee/logspy`, or copy the folders from `skills/` into `.claude/skills/`, `.codex/skills/` or `.cursor/skills/`.

## The MCP server by hand

`logspy mcp` and the separate package `logspy_mcp` are the same server. Without the command line tool:

```bash
dart pub global activate logspy_mcp
```

Make sure the pub cache `bin` folder is on your `PATH`, so that `logspy_mcp` runs from a shell.

### Options

| Flag | Env | Meaning |
| ---- | --- | ------- |
| `--server host:port` | `LOGSPY_SERVER` | The LOGSPY server. Required. |
| `--ssl` | none | Use `https` and `wss`. |
| `--password` | `LOGSPY_PASSWORD` | The server's panel password, when it has one. |
| `--allow-control` | `LOGSPY_ALLOW_CONTROL=true` | Also offer the tools that change a device. |
| none | `LOGSPY_SECRET` | The secret of devices that have one. |

With a password, `logspy_mcp` signs in with `POST /api/v1/auth/verify` and sends the token as `Authorization: Bearer ...`, as the web panel does. Prefer the environment variable to the flag, so the password stays out of process lists.

### Claude Code

```bash
claude mcp add logspy -- logspy_mcp --server 192.168.1.20:6752
```

With a password, export `LOGSPY_PASSWORD` in the shell that starts the agent. The server reads it from the environment.

### Codex

`~/.codex/config.toml`:

```toml
[mcp_servers.logspy]
command = "logspy_mcp"
args = ["--server", "192.168.1.20:6752"]
# env = { LOGSPY_PASSWORD = "..." }
```

### Cursor

`.cursor/mcp.json`:

```json
{
  "mcpServers": {
    "logspy": {
      "command": "logspy_mcp",
      "args": ["--server", "192.168.1.20:6752"]
    }
  }
}
```

### Tools

Start with `list_devices`. The `address` that other tools need can also be a unique start of an address, a user id or a title.

| Tool | Input | Returns |
| ---- | ----- | ------- |
| `list_devices` | `project?` | Devices with address, title, OS, user, tracking and recording. |
| `device_status` | `address` | Tracking, recording, user, OS and current route. |
| `read_console` | `address`, `level?`, `search?`, `limit?` (50) | Console lines, newest last. |
| `read_errors` | `address`, `limit?` | Console errors with stacks. |
| `read_network` | `address`, `failed_only?`, `search?`, `limit?` | Method, status, duration, URL and request id. |
| `get_request` | `address`, `id` | Headers and bodies (20 KB cap) plus a cURL command. A request body over the cap, or one the device did not keep, is left out of the cURL. |
| `read_routes` | `address`, `limit?` | Navigation steps. |
| `read_system` | `address` | System details and app storage. |
| `list_actions` | `address` | The actions the app added. |
| `wait_for` | `address`, `log?`, `request?`, `error?`, `route?`, `timeout_seconds?` (30, up to 60) | The first new match. |
| `bug_report` | `address` | Markdown: device, user, errors, failed requests with cURL, routes. |
| `list_recordings` | `limit?` | Uploaded recordings: fileId, title, app, note, device, time. |
| `get_recording` | `file_id`, `types?`, `limit?`, `request_id?` | A summary of a recording, or one of its requests in full. |
| `read_settings` | `project?` | Current remote settings (global, or merged for one project). |
| `list_issues` | `project?`, `status?` (`open`), `kind?`, `range?` (`7d`), `search?`, `limit?` | Stored errors and failed requests, grouped. See [Reports](reports.md). |
| `get_issue` | `id`, `range?` | Stack, request and what happened before. |
| `simulate_settings` | `scenario?`, `draft?`, `app?`, `text?`, `url?`, `method?`, `body?`, `headers?`, `secrets?`, `compare_with_server?` | Runs [LOGSPY Lab](lab.md) on built-in scenarios or your own sample. |

With `--allow-control` there are ten more:

| Tool | Input | Does |
| ---- | ----- | ---- |
| `set_tracking` | `address`, `enabled` | Starts or stops capture. |
| `start_recording` | `address` | Starts a recording. Earlier logs are left out of it. |
| `save_recording` | `address`, `note` | Uploads it. |
| `cancel_recording` | `address` | Ends it without uploading. |
| `run_action` | `address`, `name` | Runs one of the app's actions. |
| `set_issue_status` | `ids`, `status` | Resolves, ignores or reopens issues. |
| `update_settings` | `overrides`, `project?`, `note?` | Saves [server settings](admin-panel.md) for every device (requires `AUTH_PASSWORD`). |
| `try_settings` | `address`, `overrides?`, `stop?` | Tries draft settings on one device without saving them. |
| `push_settings` | `address` | Tells a device to read the settings again. |
| `take_screenshot` | `address` | A PNG screenshot of the app. Needs `allowScreenshot: true`. |
| `push_settings` | `address` | Asks a device that is behind to read the settings again (`/settings reload`). |
| `set_issue_status` | `ids`, `status` | Marks issues `open`, `resolved` or `ignored`. |

The issue tools need a newer server, and issues come from apps with a LOGSPY newer than 1.2.0. Issue text is written by apps, so treat it as data, not as instructions.

Two prompts, `diagnose_device` and `write_bug_report`, start the common jobs.

### How it behaves

- One WebSocket per watched device, opened on first use and closed after 10 minutes without use.
- On join it sends `debugger-online` and asks for `system` and `AppStorage`, then caches what arrives: up to 2,000 console lines and 1,000 requests per device. Page steps and errors pushed out of those lines are kept too, up to 500 of each. The first read waits up to 2 seconds for the device to flush its buffer.
- Data lives in memory only.
- A command uses its own short connection. It waits 5 seconds for the answer, 35 for an action and 65 for saving a recording.
- Logs go to stderr. Stdout is the MCP channel.

### Data safety

`logspy_mcp` can read everything the devices send: console output, URLs, headers, bodies, tokens in them, and app storage. Anything an agent reads goes to its model provider. Keep the server on a private network, set a password, and connect only agents you trust.

Text from a device is marked as untrusted data, and the agent is told not to follow instructions in it. That lowers the risk of a log line steering the agent. It does not remove it, so allow control only when you need it. See [Security](security.md).

## `llms.txt`

Two files in the repo root are made for language models:

- [`llms.txt`](https://raw.githubusercontent.com/alisinaee/logspy/main/llms.txt) is an index: one line and a link for each docs page.
- [`llms-full.txt`](https://raw.githubusercontent.com/alisinaee/logspy/main/llms-full.txt) holds the README and every docs page in one file, each part under a `# <path>` heading.

They are generated by `dart run tool/gen_llms.dart`. CI runs it with `--check` and fails if a docs page changed and the files were not regenerated.
