# logspy_cli

<p>
  <a href="https://pub.dev/packages/logspy_cli"><img src="https://img.shields.io/pub/v/logspy_cli?label=pub&color=8B5CF6" alt="pub version"></a>
  <a href="https://pub.dev/packages/logspy_cli/score"><img src="https://img.shields.io/pub/points/logspy_cli" alt="pub points"></a>
  <a href="https://pub.dev/packages/logspy_cli/score"><img src="https://img.shields.io/pub/likes/logspy_cli" alt="pub likes"></a>
  <a href="https://pub.dev/packages/logspy_cli/score"><img src="https://img.shields.io/pub/dm/logspy_cli?color=8B5CF6" alt="pub monthly downloads"></a>
  <a href="https://github.com/alisinaee/logspy/blob/main/LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT license"></a>
</p>

The `logspy` command: read and control Flutter apps that run [LOGSPY](https://pub.dev/packages/logspy), from a terminal, a script or an AI agent.

<p>
  <b><a href="https://alisinaee.github.io/logspy/">Try the live demo</a></b>
  &nbsp;&middot;&nbsp;
  <b><a href="https://alisinaee.github.io/logspy/docs/">Documentation</a></b>
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/cli.gif" alt="Streaming live Flutter device logs, errors and network requests from the terminal" width="680">
</p>

```sh
dart pub global activate logspy_cli
logspy server run            # keeps running; skip if you already run a server

# in a second terminal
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
| `diff <device> <idA> <idB>` | Compare two requests. |
| `screenshot <device>` | A PNG of the app (needs `allowScreenshot: true`). `--out`. |
| `wait <device>` | Until `--log`, `--request`, `--error` or `--route` happens. `--timeout`. |
| `report <device>` | Markdown bug report. `--out`. |
| `track on\|off <device...>` | Start or stop capture. `--all`, `--yes`. |
| `record start\|save\|cancel <device>` | Record and upload. `save --note`. |
| `actions <device>`, `run <device> <action>` | The app's own actions. |
| `recordings list\|show\|download` | Uploaded recordings. |
| `symbols list\|upload <file>` | Symbol maps on the server. `upload` needs `--project`, `--version` and `--platform`; `--format`. |
| `settings get\|set\|reset\|schema\|history\|rollback\|push\|try` | [Server settings](https://github.com/alisinaee/logspy/blob/main/docs/admin-panel.md): read, save, roll back, ask a device that is behind to read them again, or try a draft on one device. |
| `issues [list]`, `issues show <id>` | Errors and failed requests the server stored (needs a server and apps newer than 1.2.0, and reports on). `--project`, `--status`, `--kind`, `--range`, `--search`, `--limit`, `--json`. |
| `issues resolve\|ignore\|reopen <id...>` | Triage them. |
| `lab run\|open` | [Lab](https://github.com/alisinaee/logspy/blob/main/docs/lab.md): show what a device would send under draft settings (`--settings`, `--app`, `--secret`, `--project`, `--compare`, `--offline`; exit 1 when a secret is visible, 2 on an error), or open `/#/lab`. |
| `open [device]` | The web panel in a browser. |
| `server run` | [The server without Docker](https://github.com/alisinaee/logspy/blob/main/docs/cli.md#run-a-server). `--port`, `--update`, `--program`, `--verbose`, `--dry-run`. |
| `server start\|stop\|status\|logs` | The server with Docker. `--dry-run`. |
| `use <server>` | Save the default server. |
| `setup`, `doctor` | Prepare and check the Flutter app in this folder. |
| `mcp` | Run the MCP server. `--allow-control`. |
| `agent install [claude\|codex\|cursor]` | Add the MCP server and skills to this project. `--dry-run`, `--yes`. |
| `agent-guide`, `schema --json` | Help for AI agents and scripts. |
| `completion bash\|zsh\|fish\|powershell`, `version` | Shell completion and version. |

`track`, `record`, `actions` and `run` need remote control. `devices` and `status` say when it is missing: `no remote` means the app set `remoteControl: false`, `old sdk` means it needs LOGSPY 1.1 or later.

## Issues

Reports are off until you turn them on, because the server then stores data:

```sh
logspy settings set reports.errors=true    # and reports.requests=true
logspy issues
logspy issues show <id>
logspy issues resolve <id>
```

Server settings and the Lab are in 1.2.0; apps with LOGSPY 1.1.x or older do not read the settings. Issues need a server and apps newer than 1.2.0.

## Options and environment

| Setting | Meaning |
| --- | --- |
| `--server host:port` | The server. Else `LOGSPY_SERVER`, else the one saved by `use`. |
| `--ssl` | Use `https` and `wss`. |
| `--json` | Stable JSON on the reading commands. Following prints one object per line. |
| `--no-color`, `NO_COLOR` | No colors. |
| `LOGSPY_PASSWORD` | Server password, needed to save settings and, when the server has one, to read them all. Without it you are asked on a terminal. |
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

Text from devices is untrusted. Terminal control codes are removed before printing, generated cURL commands quote unusual HTTP methods and omit unsafe multipart filenames, and compressed recording items are capped at 16 MB when decoded. Passwords, room secrets, `Bearer`/`Basic` tokens, raw JWTs and secret header lines are scrubbed from errors and `logspy report`. Output can still hold personal data your app logs, so mind where you paste it.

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
| [`logspy_mcp`](https://pub.dev/packages/logspy_mcp) | MCP server for Claude Code, Codex, and Cursor. |
| [`logspy_cli`](https://pub.dev/packages/logspy_cli) | The `logspy` command line for terminals, scripts, and agents (this package). |

## Support LOGSPY

If `logspy_cli` helps you debug faster, consider giving it a **like on [pub.dev](https://pub.dev/packages/logspy_cli)** and a **star on [GitHub](https://github.com/alisinaee/logspy)**.

## Author & license

Created and maintained by **Ali Sinaee** — [Website](https://alisinaee.github.io) · [GitHub](https://github.com/alisinaee) · [LinkedIn](https://www.linkedin.com/in/alisinaee/)

MIT © 2026-present [Ali Sinaee](https://alisinaee.github.io). See [LICENSE](https://github.com/alisinaee/logspy/blob/main/packages/logspy_cli/LICENSE).
