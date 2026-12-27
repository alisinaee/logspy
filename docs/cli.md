# Command line

The `logspy` command does from a terminal what the panel does in a browser: find a device, read its logs, turn tracking on, record, and write a bug report. It is made for people, scripts and AI agents.

![Terminal CLI and AI agent workflow showing read-only commands, opt-in control tools, server connection, and deliverables](assets/cli-agent-workflow.svg)

## Install

```bash
dart pub global activate logspy_cli
```

Make sure the pub cache `bin` folder is on your `PATH`. Then start a server, or use the one you have, and save its address:

```bash
logspy server run              # keeps running here; use a second terminal for the rest
logspy use localhost:6752      # saved for the next commands
logspy devices
```

## Run a server

```bash
logspy server run                      # no Docker needed, Ctrl+C stops it
logspy server run --port 7000          # another port, remembered for the next run
logspy server run --update             # get the newest server first
AUTH_PASSWORD=choose-one logspy server run
```

`server run` needs a `logspy_cli` newer than 1.3.0. The first time it downloads the server for your system from [GitHub releases](https://github.com/alisinaee/logspy/releases) and compares it with its SHA-256 checksum. macOS, Linux and Windows work, on x64 and arm64.

- **Data.** Recordings, settings and reports stay in `~/.config/logspy/server` (`%APPDATA%\logspy\server` on Windows). Delete that folder to start over.
- **Password.** Without one, anyone on your network can open the panel. The server saves `AUTH_PASSWORD` in `config.json` in that folder, so you set it once.
- **Firewall.** The first time, macOS or Windows may ask whether the server may accept connections. Allow it, or a phone cannot reach it.
- **No internet.** Download the file on another computer and pass it: `logspy server run --program ./logspy-server-linux-x64`.

With Docker, the server keeps running in the background:

```bash
logspy server start
logspy server status
logspy server logs --follow
logspy server stop                     # its data stays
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
logspy diff u_82 <idA> <idB>            # compare two requests
logspy screenshot u_82 --out shot.png  # needs allowScreenshot: true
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

## Symbol maps

```bash
logspy symbols list
logspy symbols upload map.json --project my-app --version 1.2.3 --platform web
```

`--format` is `sourcemap` (default) or `dart-symbols`.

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

## Issues

Read and triage the errors and failed requests the server stored. They need a newer server, [reports](reports.md) switched on, and apps with a LOGSPY newer than 1.2.0.

```bash
logspy issues                          # open issues, last 7 days
logspy issues list --project shop --status all --kind request --range 30d
logspy issues list --search timeout --limit 20 --json
logspy issues show <id>                # stack and what happened before
logspy issues resolve <id> <id>        # also: ignore, reopen
```

The server and the password are given as for the settings commands.

## Remote settings and Lab

Change the server's settings from the terminal (see [Admin Panel](admin-panel.md) and [Settings reference](settings-reference.md)). This is available since 1.2.0.

```bash
logspy settings get                         # global settings that are set
logspy settings get --project shop --all    # what a project gets, with unset values
logspy settings schema --group privacy      # every setting, works offline
logspy settings set privacy.keys=iban capture.print=false --note "Hide IBAN"
logspy settings set --file overrides.json --project shop
logspy settings reset privacy.keys          # or a group id, or --all --yes
logspy settings history
logspy settings rollback 2 --yes --note "Revert"
logspy settings push u_82                   # ask a device that is behind to read again (or --all)
logspy settings try u_82 theme.accent=#2563EB   # this device only, not saved
logspy settings try u_82 --stop
```

Saving and rolling back need `AUTH_PASSWORD` on the server, and the command reads it from `LOGSPY_PASSWORD`. A list or map you `set` replaces the saved one. `push` is rarely needed: connected devices read a saved change by themselves.

See what a device would send under draft settings (see [LOGSPY Lab](lab.md)):

```bash
logspy lab run --offline
logspy lab run payment-pii --offline
logspy lab run --settings draft.json --compare
logspy lab run --scenario payment-pii --set privacy.patterns=card,phone,iran_national_id --compare
logspy lab run --offline --url "https://api.test/pay?tenant=abc123" --secret abc123 --set privacy.keys=tenant
logspy lab open                             # open /#/lab (--print for the address only)
```

`lab run` exits with 1 only when a planted secret is visible and with 2 on an error, which makes it usable [in CI](lab.md#in-ci).

### Settings files

`settings set --file`, `lab run --settings` and `settings try` read:

- an object of settings, nested or with dotted keys;
- the panel's **Export JSON** file;
- the output of `settings get --json`, with or without `--project`.

From a whole document one part is used, and the command says which on stderr: its `settings`, or with `--project` the override of that project when it has one. Other project overrides in the file are never saved. A whole document holds every setting, so saving it also clears what it leaves unset.

A time zone can be typed as `UTC+3`, `+3` or `utc+03:30`; it is saved as `UTC+03:00` or `UTC+03:30`. `local` and `utc` also work, up to 14 hours either way.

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

`lab run` differs: 1 means a planted secret is visible, and every error is 2.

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
logspy completion zsh          # shell completion: bash, zsh, fish or powershell
```

`agent install` shows what it will write and asks first. See [AI agents](agents.md).
