# Command line

The `logspy` command does from a terminal what the panel does in a browser: find a device, read its logs, turn tracking on, record, and write a bug report. It is made for people, scripts and AI agents.

![Terminal CLI and AI agent workflow showing read-only commands, opt-in control tools, server connection, and deliverables](assets/cli-agent-workflow.svg)

## Install

```bash
dart pub global activate logspy_cli
```

Make sure the pub cache `bin` folder is on your `PATH`. Then start a server, or use the one you have, and save its address:

```bash
logspy server start            # runs the server with docker
logspy use localhost:6752      # saved for the next commands
logspy devices
```

## Name a device

`<device>` is an address from `logspy devices`, a unique start of one, a user id set with `LogSpy.identify`, or a title. When several devices match, the command changes nothing and lists them.

## Read

```bash
logspy status u_82                     # tracking, recording, user, OS
logspy logs u_82 --follow              # live console, Ctrl+C to stop
logspy errors u_82                     # errors with stack traces
logspy network u_82 --failed           # no answer, status 400 and up, or a socket that broke
logspy request u_82 <id> --curl        # one request as cURL
logspy routes u_82                     # the screens the user went through
logspy storage u_82
logspy system u_82
```

## Control

```bash
logspy track on u_82                   # start capture on one device
logspy track on --all                  # on every connected device, asks first
logspy record start u_82
logspy record save u_82 --note "Total is wrong after a coupon"
logspy actions u_82                    # what the app offers
logspy run u_82 "Clear cache"
```

These need LOGSPY 1.1.0 or later in the app. In `logspy devices`, `old sdk` means the app has an older version, and `no remote` means it turned remote control off. See [Track, record and act](remote-control.md).

## Wait for a bug

`wait` ends when something new happens on the device, so a script can react to it:

```bash
logspy wait u_82 --error --timeout 5m && logspy report u_82 --out bug.md
logspy wait u_82 --request /api/checkout
```

`report` writes one Markdown file with the device, the user, errors, failed requests with cURL, and the last screens.

## Recordings

```bash
logspy recordings list
logspy recordings show <fileId>
logspy recordings download <fileId>
```

## In scripts and CI

- `--json` gives stable JSON. With `--follow` and `--watch` it is one object per line.
- Results go to stdout, notes to stderr.
- `logspy schema --json` describes every command, option and exit code.

| Exit code | Meaning |
| --------- | ------- |
| 0 | Done |
| 1 | Failed |
| 2 | Not found, or the name matches several devices |
| 3 | Timed out |
| 64 | Wrong usage |

## Settings

| Setting | Meaning |
| ------- | ------- |
| `--server host:port` | The server. Without it: `LOGSPY_SERVER`, then the one saved by `logspy use`. |
| `--ssl` | Use `https` and `wss`. |
| `LOGSPY_PASSWORD` | The server's password. Without it you are asked in a terminal. |
| `LOGSPY_SECRET` | The secret of devices that have one. |
| `--no-color`, `NO_COLOR` | No colours. |

Passwords and secrets are never printed or saved.

## Set up an app or an agent

```bash
logspy setup                   # prepare the Flutter app in this folder
logspy doctor                  # check the app and the server
logspy agent install           # give Claude Code, Codex or Cursor the tools
logspy completion zsh          # shell completion: bash, zsh or fish
```

`agent install` shows what it will write and asks first. See [AI agents](agents.md).
