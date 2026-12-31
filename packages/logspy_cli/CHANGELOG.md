# Changelog

## 1.5.3 - 2026-12-31

- Version bump to match the other LOGSPY packages.

## 1.5.2 - 2026-12-30

- Version bump to match the other LOGSPY packages.

## 1.5.1 - 2026-12-27

- Changed: the bundled `logspy-setup` skill also names the other LOGSPY adapter packages.

## 1.5.0 - 2026-12-27

- Added: `logspy completion powershell` prints a PowerShell completion script ([#82](https://github.com/alisinaee/logspy/issues/82)).

## 1.4.0 - 2026-12-26

- Added: `logspy server run` runs the LOGSPY server without Docker, on macOS, Linux and Windows. It downloads the server once, checks its SHA-256, and prints the panel address and the `flutter run` command for a phone. `--port`, `--update`, `--program`, `--verbose` and `--dry-run`.
- The error of `logspy server start` without Docker names `logspy server run`.

## 1.3.0 - 2026-12-25

- Added: `logspy issues [list]`, `issues show` and `issues resolve|ignore|reopen` for the errors and failed requests a server newer than 1.2.0 stores; `settings` keeps the new `reports` group and still saves to older servers.

## 1.2.0 - 2026-12-25

- Added: `logspy settings get|set|reset|schema|history|rollback|try|push` to read, change and try the server's settings.
- Added: `logspy lab run` shows what a device would send under a set of settings, on 13 built-in samples or your own data, with or without a server. It exits 1 when a secret is visible and 2 on errors, for use in CI. `logspy lab open` opens the page.
- Added: the bundled agent skills and `agent-guide` cover the settings and the Lab.
- Fixed: in an app that logs a lot, whoever connected later saw no page steps and no errors from before. `logspy routes`, `errors` and `report` now keep them, up to 500 of each, after newer lines have pushed them out of the console ([#72](https://github.com/alisinaee/logspy/issues/72)).
- `logspy network` shows when the device cut a body, with its real size, and leaves a cut request body out of the cURL command.
- Updated pub.dev metadata (`homepage`, `documentation`, `description`, `topics`), added a screenshot, and expanded the README with badges, a live preview, and package family links.
- Fixed: `logspy recordings` showed the name of the app as the title of a recording. It now shows the title it was saved with, and the app in a column of its own ([#20](https://github.com/alisinaee/logspy/issues/20)).
- Fixed: `logspy setup` and `logspy doctor` did not use the server saved with `logspy use` ([#19](https://github.com/alisinaee/logspy/issues/19)).
- Fixed: `logspy network` showed a WebSocket with its close code as if that were an HTTP status, and `--failed` listed every closed one. It is now `WS open` or `WS closed 4000`. With `--json` each request has its `type` ([#39](https://github.com/alisinaee/logspy/issues/39)).
- Hardened `logspy report`, cURL output and recording decoding through `logspy_mcp` (expanded secret redaction, quoted HTTP methods, safe multipart filenames and a 16 MB decompression cap per recording item).
- Added author branding, portfolio, GitHub, and LinkedIn links to the README.

## 1.1.2 - 2026-12-25

- Added CLI and AI agent workflow diagram to the README.

## 1.1.1 - 2026-12-23

- Version bump to match the other LOGSPY packages.

## 1.1.0 - 2026-12-22

- First version of the `logspy` command line: list devices and read their logs, errors, requests, routes, storage and system details.
- Control devices: `track`, `record`, `actions` and `run`, plus `wait`, `report` and `recordings`.
- `server` runs the LOGSPY server with docker, and `setup` and `doctor` prepare a Flutter app.
- Agent support: `mcp`, `agent install`, `agent-guide`, `schema --json` and shell completion.
