# Changelog

## 1.5.3 - 2026-12-31

- Fixed: a cut body keeps a long unbroken string (shared body rules).

## 1.5.2 - 2026-12-30

- Version bump to match the other LOGSPY packages.

## 1.5.1 - 2026-12-27

- Fixed: without `--allow-control`, the `list_actions` description no longer points to `run_action`, which is not there.
- Fixed: with `--allow-control`, the instructions for the agent also name `take_screenshot` as a tool to use only when asked.

## 1.5.0 - 2026-12-27

- Fixed: widened `web_socket_channel` (`>=2.4.0 <4.0.0`) and `http` (`>=1.0.0 <2.0.0`) constraints ([#88](https://github.com/alisinaee/logspy/issues/88)).

## 1.4.0 - 2026-12-26

- Added: multi-SDK recognition for `logspy-js`, `logspy-rn`, `logspy-swift`, `logspy-android`, and `ipados` room names in `osOf`, `sdkOf`, and `remoteControl`.

## 1.3.0 - 2026-12-25

- Added: tools `list_issues` and `get_issue`, and with `--allow-control` `set_issue_status`, for the issues a server newer than 1.2.0 stores; `update_settings` still saves to older servers.

## 1.2.0 - 2026-12-25

- Added: tools `read_settings` and `simulate_settings`, and with `--allow-control` also `update_settings`, `try_settings` and `push_settings`.
- Added: `settings`, `saveSettings`, `settingsHistory`, `rollbackSettings`, `trySettings`, `pushSettings`, `settingsUrl` and `labUrl` on `LogspyClient`, the settings catalog, and `runLab`: LOGSPY Lab, which runs the device's own rules on built-in samples or your own.
- Fixed: in an app that logs a lot, whoever connected later saw no page steps and no errors from before. `read_routes`, `read_errors` and `bug_report` now keep them, up to 500 of each, after newer lines have pushed them out of the console ([#72](https://github.com/alisinaee/logspy/issues/72)).
- Fixed: bug reports showed secret headers such as `x-api-key` and `cookie` in their cURL commands.
- Fixed: a cURL command could send a second local file when the name of an uploaded file had a comma, or the name of its field an `=`.
- Fixed: a device that comes back to the same room can be listed twice for up to 30 s, when its old connection was cut off. The tools now follow the newest one, and commands go to it only.
- A body that the device cut is now said to be cut, with its real size, and a cut request body is not put into the cURL command.
- Updated pub.dev metadata (`homepage`, `documentation`, `description`, `topics`), added a screenshot, and expanded the README with badges, a live preview, and package family links.
- Fixed: `list_recordings` and `get_recording` showed the name of the app as the title of a recording. They now show the title it was saved with, and the app on its own ([#20](https://github.com/alisinaee/logspy/issues/20)).
- Fixed: cURL commands sent the note of a body that the device did not keep, images and multipart forms as text. Missing bodies are now a comment, forms use `--form`, and `HEAD` requests use `--head` ([#17](https://github.com/alisinaee/logspy/issues/17)).
- Fixed: a WebSocket was shown with its close code as if that were an HTTP status, and even a normal close counted as a failed request. It is now `WS open` or `WS closed 4000`. The JSON summary of a request has its `type` ([#39](https://github.com/alisinaee/logspy/issues/39)).
- Fixed: cURL output left unusual HTTP methods unquoted and emitted multipart filenames with path traversal or curl option characters. Unsafe methods are now quoted and unsafe filenames are omitted as comments.
- Fixed: decoding a compressed recording item had no decompressed size limit. Items expanding past 16 MB are now rejected safely.
- Hardened `redact()` to also hide `Basic` credentials, `api_key=`/`pwd=`, raw JWTs and inline secret header lines.
- Added author branding, portfolio, GitHub, and LinkedIn links to the README.

## 1.1.2 - 2026-12-25

- Added CLI and AI agent workflow diagram to the README.

## 1.1.1 - 2026-12-23

- Version bump to match the other LOGSPY packages.

## 1.1.0 - 2026-12-22

- New library `package:logspy_mcp/client.dart`: devices with parsed tags, commands, live events, recordings and bug reports.
- New read tools `device_status`, `list_actions`, `wait_for` and `bug_report`, and prompts `diagnose_device` and `write_bug_report`.
- Control tools `set_tracking`, `start_recording`, `save_recording`, `cancel_recording` and `run_action`, only with `--allow-control` or `LOGSPY_ALLOW_CONTROL=true`. The default stays read-only.
- Tools take a user id or a title as well as an address, and `get_recording` takes `request_id`.
- Text from devices is wrapped in `<device-data-…>` tags and stripped of terminal control codes.
- Rooms with a secret work with `LOGSPY_SECRET`.

## 1.0.0 - 2026-12-22

- First stable release.
- **Breaking:** `package:logspy_mcp/logspy_mcp.dart` exports only `run` and `buildParser`. The command line and the tools are unchanged.
- Tool errors and log lines no longer show room secrets, passwords or tokens.
- `get_request` leaves a request body over 20 KB out of the cURL command, and says so.
- Calls made while a room is still loading wait for it, and a refused join is reported as an error instead of an empty result.
- Needs `dart_mcp` 0.3.1 or later.

## 1.0.0-beta.1

- First public beta.
- Read-only MCP server over stdio with tools to list devices and read console, errors, network requests, navigation steps, system details and uploaded recordings. Supports servers with a password.
