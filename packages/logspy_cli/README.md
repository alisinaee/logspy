# logspy_cli

The `logspy` command: read and control Flutter apps that run [LOGSPY](https://pub.dev/packages/logspy), from a terminal, a script or an AI agent.

```sh
dart pub global activate logspy_cli
logspy server start          # needs docker; skip if you already run a server
logspy use localhost:6752
logspy devices
logspy errors u_82
```

## How it works

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/cli-agent-workflow.svg" alt="Terminal CLI and AI agent debugging workflow with read-only commands and opt-in device control" width="760">
</p>

## Commands

`<device>` is an address, a unique address prefix, a user id or a title.

| Command | Does |
| --- | --- |
| `devices` | List devices. `--project`, `--user`, `--tracking`, `--recording`, `--watch`. |
| `status`, `system`, `storage`, `routes <device>` | What a device is doing. |
| `logs <device>` | Console. `--follow`, `--level`, `--search`, `--limit`. |
| `errors <device>` | Errors with stacks. |
| `network <device>` | Requests. `--failed`, `--search`, `--follow`. |
| `request <device> <id>` | One request in full. `--curl`. |
| `wait <device>` | Until `--log`, `--request`, `--error` or `--route` happens. `--timeout`. |
| `report <device>` | Markdown bug report. `--out`. |
| `track on\|off <device...>` | Start or stop capture. `--all`, `--yes`. |
| `record start\|save\|cancel <device>` | Record and upload. `save --note`. |
| `actions <device>`, `run <device> <action>` | The app's own actions. |
| `recordings list\|show\|download` | Uploaded recordings. |
| `open [device]` | The web panel in a browser. |
| `server start\|stop\|status\|logs` | The server with docker. `--dry-run`. |
| `use <server>` | Save the default server. |
| `setup`, `doctor` | Prepare and check the Flutter app in this folder. |
| `mcp` | Run the MCP server. `--allow-control`. |
| `agent install [claude\|codex\|cursor]` | Add the MCP server and skills to this project. `--dry-run`, `--yes`. |
| `agent-guide`, `schema --json` | Help for AI agents and scripts. |
| `completion bash\|zsh\|fish`, `version` | Shell completion and version. |

`track`, `record`, `actions` and `run` need remote control. `devices` and `status` say when it is missing: `no remote` means the app set `remoteControl: false`, `old sdk` means it needs LOGSPY 1.1 or later.

## Options and environment

| Setting | Meaning |
| --- | --- |
| `--server host:port` | The server. Else `LOGSPY_SERVER`, else the one saved by `use`. |
| `--ssl` | Use `https` and `wss`. |
| `--json` | Stable JSON on the reading commands. Following prints one object per line. |
| `--no-color`, `NO_COLOR` | No colors. |
| `LOGSPY_PASSWORD` | Server password. Without it you are asked on a terminal. |
| `LOGSPY_SECRET` | Secret of rooms that have one. |

Results go to stdout, everything else to stderr.

| Exit code | Meaning |
| --- | --- |
| 0 | Ok |
| 1 | Failed |
| 2 | Not found, or the name matches several |
| 3 | Timeout |
| 64 | Wrong usage |

## Safety

Text from devices is untrusted. Terminal control codes are removed before printing. Passwords and room secrets are never printed or saved. Output can still hold personal data and tokens your app logs, so mind where you paste it.

## Author & license

Created and maintained by **Ali Sinaee** — [Website](https://alisinaee.github.io) · [GitHub](https://github.com/alisinaee) · [LinkedIn](https://www.linkedin.com/in/alisinaee/)

MIT © 2026-present [Ali Sinaee](https://alisinaee.github.io). See [LICENSE](https://github.com/alisinaee/logspy/blob/main/packages/logspy_cli/LICENSE).
