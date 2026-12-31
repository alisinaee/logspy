# Changelog

All LOGSPY packages share one version. Breaking changes are listed in
[MIGRATION.md](https://github.com/alisinaee/logspy/blob/main/MIGRATION.md).

## 1.5.3 - 2026-12-31

- Fixed: 30 of the 100 hourly reports are kept for crashes, so a burst of logged errors cannot hide a later crash.
- Fixed: a cut request or response body keeps a long unbroken string instead of showing almost nothing.

## 1.5.2 - 2026-12-30

- Added: a Hindi translation of the on-device viewer (`example/lib/looks/strings_hi.dart`), linked from the customization docs.
- Documentation: the README's package table lists all fifteen LOGSPY packages.

## 1.5.1 - 2026-12-27

- Added: `LogSpyIntegration.claimDuring`, so an add-on can stop the `dart:io` capture from recording a request the add-on already records.
- Fixed: the server now accepts the API tokens (`lspy_...`) made in the panel, limited by their scopes and role. It needs a server 1.5.1 or newer. See [Use a token](https://github.com/alisinaee/logspy/blob/main/docs/admin-panel.md#use-a-token).

## 1.5.0 - 2026-12-27

- Added: the Network list and request header show the GraphQL `operationName` from JSON request bodies, and search matches it ([#81](https://github.com/alisinaee/logspy/issues/81)).
- Changed: the README is in layers: a short start on the first screen, then features, screenshots, how it works, integrations and configuration.
- Added: opt-in network mocking/fault injection (`LogSpyConfig.allowNetworkMock`, `LogSpyMockRule`, `LogSpy.addMockRule`, `/mock`) and editable `SharedPreferences` (`LogSpyConfig.allowStorageEdit`, `/storage set|del`; `logspy.*` protected).
- Added: opt-in performance telemetry (`LogSpyCapture.performance`, `LogSpy.markStartup`, `/perf` with FPS, p95 build/raster, jank count, and native RSS memory).
- Added: opt-in screenshot capture (`LogSpyConfig.allowScreenshot`, `LogSpyMask`, `LogSpy.takeScreenshot`, `/screenshot`), shake hook (`LogSpyUi.openOnShake`, `LogSpy.triggerShake`), `LogSpyTestBundle`, and SSE (`EventSource`) capture (`LogSpyIntegration.startEventStream`).
- Added: companion packages `logspy_core` (pure Dart), `logspy_graphql`, `logspy_grpc`, `logspy_chopper`, `logspy_hive`, `logspy_drift`, plus `logspy_logger`, `logspy_logging`, `logspy_bloc`, and `logspy_riverpod`.
- Added: pluggable read-only storage API (`LogSpyStorageProvider`, `LogSpyIntegration.registerStorageProvider`, `unregisterStorageProvider`) and opt-in `SharedPreferencesAsync` support (`LogSpyCapture.sharedPreferencesAsync` and `LogSpyAsyncSharedPreferencesProvider`). Every provider's keys and values pass through LOGSPY's redaction pipeline.
- Added: `LogSpyLogEntry.sourceName` preserving the specific integration source (e.g. `logger`, `logging`, `bloc`, `riverpod`, `talker`).
- Added: **Copy bug report** action in the on-device viewer to copy a paste-ready Markdown summary (device facts, recent errors, failed requests, navigation trail, console, and storage).
- Added: collapsible **Tree / Raw** JSON viewer and inline search inside request and response body cards on the device.
- Added: optional `LogSpyConfig.ingestKey` (`--dart-define=LOGSPY_INGEST_KEY=...`) sent as `X-LogSpy-Key` on settings fetches and report posts, and added `x-logspy-key` to default redacted headers.
- Fixed: widened dependency lower bounds (`web_socket_channel >=2.4.0`, `share_plus >=7.2.0`, `package_info_plus >=4.0.0`, `device_info_plus >=9.0.0`, `web >=0.5.1`) so `flutter pub get` resolves in apps pinned to older major versions ([#88](https://github.com/alisinaee/logspy/issues/88)).

## 1.4.0 - 2026-12-26

- Added: LOGSPY works without a server. With `LOGSPY_ENABLED=true` and no `LOGSPY_SERVER`, the floating button and the viewer show the logs on the device, and nothing is sent. `dart run logspy:doctor` without a server address now skips the server checks instead of failing.
- Changed: a build that sets `LOGSPY_ENABLED=true` but no `LOGSPY_SERVER`, or `LogSpyConfig(enabled: true, server: '')`, used to leave LOGSPY off. It now shows the button and the viewer. Leave `LOGSPY_ENABLED` out to keep it off.
- Changed: a much shorter README that starts with a two-minute try. The details are in the docs.
- Changed: the pub.dev description, so more searches find the package.

## 1.3.0 - 2026-12-25

- Added: reports. Once an admin switches them on in the panel, errors and failed requests (no answer, or status 500 and above) are sent to the server with the steps before them, secrets hidden and never with bodies or headers. Off by default; `LogSpyConfig(allowReports: false)` forbids them.

## 1.2.0 - 2026-12-25

- Added: settings from the server. The Settings page of the panel, the CLI and agents can change what an app captures, hides and shows, without a new build: capture switches, privacy rules and limits, tracking, the floating button, tabs, colours, every text and the device's name. Connected devices take a change within about two seconds, others when they next connect or start. See [Admin Panel](https://github.com/alisinaee/logspy/blob/main/docs/admin-panel.md).
- What the app's own code limits, the server cannot open: a `capture` switch the app turned off stays off, byte limits only go down, redaction names and patterns are only added, and an `onDemand` app is never started from the server.
- Added: `/settings` shows the settings in use, `/settings reload` reads them again, and `/settings try <json>` tries a draft on one device, in memory only, until `/settings try off`, a restart or 60 minutes. The room tag `settings` has the version.
- Fixed: with `capture.debugPrint` off, the text of `debugPrint` was still recorded as a `print` line. It is now not recorded at all, and still shows in the normal console.
- Fixed: in an app that logs a lot, whoever connected later saw no page steps and no errors from before. The device now keeps them, up to 500 messages and about 4 MB, after other messages have pushed them out of its history ([#72](https://github.com/alisinaee/logspy/issues/72)).
- Fixed: Undo after clearing twice now restores both batches, works in an embedded `LogSpyViewer`, and can be reached with Tab. The focus ring shows only during keyboard use.
- Fixed: `dart run logspy:setup` and `doctor` now treat a missing `LogSpy.overlay` or `LogSpy.navigatorObserver` as a hint instead of a failure, and ignore commented-out lines.
- Fixed: keyboard focus on buttons, switches, checkboxes and list rows was barely visible. Focused controls now show a high-contrast ring and focus tint matching the filter chips ([#71](https://github.com/alisinaee/logspy/issues/71)).
- Fixed: errors disappeared from the Errors tab and full export once 2,000 newer console lines arrived. Errors are now kept in their own buffer (up to 500) so ordinary logs cannot push them out ([#69](https://github.com/alisinaee/logspy/issues/69)).
- Fixed: switching back to an already-open tab in a `StatefulShellRoute.indexedStack` or `IndexedStack` added no step to Routes. LOGSPY now records a `replace` step when the displayed tab changes ([#62](https://github.com/alisinaee/logspy/issues/62)).
- Fixed: `dart run logspy:setup` reported everything in place even when `LogSpy.overlay` and `LogSpy.navigatorObserver` were missing. It now scans `lib/` and points out whichever is missing ([#57](https://github.com/alisinaee/logspy/issues/57)).
- Fixed: export filenames now name the section (`logspy-console-…`, `logspy-all-…`, `logspy-network-….har`), level filter chips match Settings (`Debug`, `Log`, `Info`, `Warning`, `Error`), the narrow toolbar drops the redundant `Actions` label, and Android toasts sit at the top clear of the clipboard card ([#48](https://github.com/alisinaee/logspy/issues/48)).
- Fixed: the Clear button emptied every tab with no explanation or way back. It now says `Clear all logs` and offers `Undo` in the toast ([#47](https://github.com/alisinaee/logspy/issues/47)).
- Fixed: a password in a form body stayed visible when the body had a line break, even only at its end.
- Fixed: a copied cURL command could send a second local file when the name of an uploaded file had a comma, or the name of its field an `=`.
- Fixed: a short line such as `main`, printed while the app handled an error, was missing because the stack trace had the same word.
- Fixed: **Copy debug link** and `LogSpy.debugLink` opened an empty page. Links copied from 1.0 and 1.1 now open too, once the server and its panel are updated. With a room secret the link opens the device list, which asks for the secret.
- Changed: a restarted app joins the same room again for 24 hours, so a shared link and an open panel tab keep working. Update the server and its panel too, so they follow the new connection.
- Fixed: stored values whose name ends in a secret name, such as `userToken` or `maps_api_key`, were sent in plain text.
- Added: text patterns that hide secrets by their shape in every text LOGSPY keeps or sends: JSON web tokens, `Bearer` and `Basic` credentials, `name=value` pairs, passwords in URLs and card numbers, and on request phone numbers and Iranian national ids. See `redactPatterns` and `consoleRedactor`.
- Changed: console lines, logged values, tags, stack traces and routes are now redacted too, including the part after a part that names a secret, as in `log('token:', data: token)`.
- Changed: of a text body over `maxBodyBytes` the start is now kept (`bodyPreviewBytes`, 200 KB) with its real size, in place of a note. New: `urlLimits`. A response that the app stopped reading is recorded up to its last delimiter.
- Added: the device applies the server's privacy policy and shows its version in the `privacy` room tag.
- Fixed: the error badge on the floating button never went down and the sheet had no shortcut to errors. The button now counts unseen errors, viewing Errors clears the count, and the sheet links straight to Errors ([#46](https://github.com/alisinaee/logspy/issues/46)).
- Fixed: Routes, Storage and System showed their empty-state messages when only the search hid entries. They now say that nothing matches your search ([#64](https://github.com/alisinaee/logspy/issues/64)).
- Fixed: a recording saved from the panel or by an agent was only called `Recording`. It now gets the same `Recording HH:mm` default title as uploads from the device ([#66](https://github.com/alisinaee/logspy/issues/66)).
- Updated pub.dev metadata (`homepage`, `documentation`, `description`, `topics`), README (badges, comparison table, detailed SVG architecture/pipeline/protocol/security/workflow diagrams, additional panel/viewer screenshots, support links), and `example/main.dart`.
- Fixed: a debug build froze when a widget threw an error or called `LogSpy.log` while building and the LOGSPY sheet was open ([#5](https://github.com/alisinaee/logspy/issues/5)).
- Fixed: the device still sent its stored values to the panel while the app had called `LogSpy.pause()` ([#7](https://github.com/alisinaee/logspy/issues/7)).
- Fixed: a request stayed pending for good, and was missing from recordings, when the app cancelled the response, took only a part of it, never read an empty one, followed a redirect itself or opened a `dart:io` WebSocket. It now finishes with the part that was read and a note ([#8](https://github.com/alisinaee/logspy/issues/8)).
- Fixed: the time of a request made with `dart:io` left out the connection, and a request that could not connect looked as if it had failed at once ([#9](https://github.com/alisinaee/logspy/issues/9)).
- Fixed: recordings lost the device's system details after 5,000 lines and requests, and the logs of the last run after 500 ([#10](https://github.com/alisinaee/logspy/issues/10)).
- Fixed: **Upload logs** on the device and saving the recording from the panel at the same moment sent the recording twice, and a server that stalled in the middle of its answer blocked every later upload until the app restarted ([#11](https://github.com/alisinaee/logspy/issues/11)).
- Fixed: a text cut in the middle of an emoji, by the app or by LOGSPY, was missing from the viewer and reported an error to the app's crash reporter. LOGSPY now cuts before the emoji and shows `�` for a half one ([#12](https://github.com/alisinaee/logspy/issues/12)).
- Fixed: console lines and recordings could name the wrong page after a dialog, `Navigator.removeRoute`, `Navigator.replace` or a page opened during `LogSpy.pause()`. With nested navigators, closing a dialog or a page of the outer one now goes back to the page inside ([#13](https://github.com/alisinaee/logspy/issues/13)).
- Fixed: a page was recorded as a sheet or a dialog when the type of its result had such a word in its name, as in `MaterialPageRoute<SheetResult>` ([#14](https://github.com/alisinaee/logspy/issues/14)).
- Fixed: an uncaught `const` exception that was thrown several times in a few seconds showed as one line ([#15](https://github.com/alisinaee/logspy/issues/15)).
- Fixed: a request body over `maxBodyBytes` sent with `LogSpyHttpClient` was recorded as empty. It now shows a note with its size, as with Dio ([#16](https://github.com/alisinaee/logspy/issues/16)).
- Fixed: **Copy cURL** sent notes such as `(body over the 2048 KB limit)`, images and multipart forms as text. Missing bodies are now a comment, forms use `--form`, and `HEAD` requests use `--head`, which does not hang. HAR exports list the fields of a form ([#17](https://github.com/alisinaee/logspy/issues/17)).
- Fixed: a secret inside a JSON value of a form field was recorded ([#17](https://github.com/alisinaee/logspy/issues/17)).
- Fixed: `setup` and `doctor` took a server given as `https://` or `wss://` for one without TLS. `setup` then wanted to allow plain http for it, and `doctor` tested the wrong port ([#18](https://github.com/alisinaee/logspy/issues/18)).
- Fixed: without a `title` in the config, recordings were uploaded with an empty app title. They now have the name shown in the device list ([#21](https://github.com/alisinaee/logspy/issues/21)).
- Fixed: the page of a request formatted its bodies and decoded its image again for every new log line, so the image blinked and frames were lost ([#22](https://github.com/alisinaee/logspy/issues/22)).
- Fixed: a long `debugPrint`, such as a widget tree, was recorded once as a whole and then again line by line ([#23](https://github.com/alisinaee/logspy/issues/23)).
- Fixed: with a server address without a port, requests to other ports of the same host were taken for LOGSPY's own and not recorded ([#24](https://github.com/alisinaee/logspy/issues/24)).
- Fixed: each Flutter error was recorded twice, once as the error and once as the text Flutter prints for it. It is now one entry, which also has what only the text had: the image, or the widget that caused it and its line in the code ([#25](https://github.com/alisinaee/logspy/issues/25)).
- Fixed: secrets with names such as `refreshToken`, `accessToken` or `clientSecret` were recorded, because only `refresh_token` and the like matched. Case, `_` and `-` no longer count, also for the names you add, and `auth_token` is a secret by default ([#27](https://github.com/alisinaee/logspy/issues/27)).
- Recording a large body is faster: looking for secrets in 2 MB of JSON takes about 3 ms in place of 30 ([#27](https://github.com/alisinaee/logspy/issues/27)).
- Fixed: stored values with a secret name, such as `token`, were shown in the viewer and sent to the panel in plain text. They are now hidden by the names in `redactBodyKeys`, also inside stored JSON ([#26](https://github.com/alisinaee/logspy/issues/26)).
- Fixed: a request that broke off while its response was read was `200 OK` in the panel, in `logspy network` and for AI tools, and `--failed` left it out. It is now failed everywhere, with the answer in its reason ([#28](https://github.com/alisinaee/logspy/issues/28)).
- Fixed: a `dart:io` request was not listed until it had its connection, so while a server could not be reached the Network tab stayed empty. It is now pending from the moment the app makes it, and requests are listed in that order ([#29](https://github.com/alisinaee/logspy/issues/29)).
- Fixed: with go_router 17 or newer and an observer in each branch, every navigation step was recorded twice ([#30](https://github.com/alisinaee/logspy/issues/30)).
- Fixed: pages without a name were listed by a class of the framework, `_PageBasedMaterialPageRoute`, or as `minified:IV` in a web release. They now have the name of their widget where it is known, or are `Unnamed page`. Paths of go_router are listed with their parameters: `product/240` and not `product/:id` ([#31](https://github.com/alisinaee/logspy/issues/31)).
- Console lines carry the page of the open tab, also after going back to a tab that was still loaded ([#30](https://github.com/alisinaee/logspy/issues/30)).
- Fixed: on Android the System tab and recordings showed a screen of 0 × 0 dp. The screen, its settings and the address of a web page are now those of the moment you look ([#32](https://github.com/alisinaee/logspy/issues/32)).
- Fixed: lines from `print` and `debugPrint` were listed after `LogSpy.log` lines, errors and pages that came later, with the time and the page of a moment too late. Everything is now in the order the app wrote it ([#33](https://github.com/alisinaee/logspy/issues/33)).
- Fixed: with LOGSPY open, keys went to the app behind it, and Escape in one of its text fields threw. Escape now goes back one step, Tab stays in LOGSPY, and your app gets its focus back afterwards ([#34](https://github.com/alisinaee/logspy/issues/34)).
- Fixed: a screen reader read the app behind LOGSPY, met buttons without a name, and could not use the filters of the viewer. The filters can be reached with Tab, too ([#35](https://github.com/alisinaee/logspy/issues/35)).
- Fixed: the lists of the viewer moved with every new entry, so older ones could not be read or tapped. A list you have scrolled, or in which you have opened a line, now stays as it is and says how much is new. Back from a request, or from another tab, it is where you left it ([#36](https://github.com/alisinaee/logspy/issues/36)).
- Fixed: on a phone in landscape the viewer was a small window with two lines in it. It now fills the screen, and the rows of the sheet are in line ([#37](https://github.com/alisinaee/logspy/issues/37)).
- Fixed: on the dark viewer over a light app the icons of the status bar stayed dark. They now suit LOGSPY while it is open, and your app again after that ([#38](https://github.com/alisinaee/logspy/issues/38)).
- Fixed: a WebSocket that the server closed with an error code was a green `GET 200`. It is now listed as `WS` with `Open` or `Closed 4000`, and the reason. Any end but a normal close counts as failed ([#39](https://github.com/alisinaee/logspy/issues/39)).
- Fixed: Back closed all of LOGSPY from Settings, from Upload and while selecting lines. It now goes one step, and Settings and Upload have a back arrow ([#40](https://github.com/alisinaee/logspy/issues/40)).
- Fixed: in a narrow window the last tabs and filters could not be reached with a mouse, and the tab that was chosen could stay out of view. Both rows can now be dragged, and the chosen tab comes into view ([#41](https://github.com/alisinaee/logspy/issues/41)).
- While you search, the numbers on the tabs are the matches in each of them ([#42](https://github.com/alisinaee/logspy/issues/42)).
- The page of a request has the bodies above the headers, each with a copy button, and no empty cards. A long body shows its first lines, with **Show all** under them. Fixed on it: a failure was stated twice, as `Failed Failed`, and *Kind* and *Made by* showed words from LOGSPY's code ([#43](https://github.com/alisinaee/logspy/issues/43)).
- Fixed: after an upload a message covered the **Done** button. It now comes up only when you closed the sheet before the upload had ended, and then for a failure too ([#44](https://github.com/alisinaee/logspy/issues/44)).
- In a browser, and with `ioHttpClient` off, the empty Network tab says which requests LOGSPY can see there ([#45](https://github.com/alisinaee/logspy/issues/45)).
- Fixed: secret query, fragment and user-info credentials in route paths and in Flutter or uncaught error messages were recorded in plain text. They are now redacted like network URLs.
- Fixed: `SharedPreferences` values bypassed custom `redactor` callbacks, raw multipart headers with extra parameters could skip redaction, and default secret keys and headers missed common auth, session and payment names (`authorization`, `cookie`, `jwt`, `session_id`, `csrf_token`, `otp`, `pin`, `cvv`, password-change fields and `X-Csrf-Token` / `X-Session-*`).
- Fixed: **Copy cURL** left unusual HTTP methods unquoted and emitted multipart filenames containing path traversal or curl option characters. Unsafe methods are now quoted and unsafe filenames are omitted as comments.
- Hardened internal IDs to use `Random.secure()` and Linux `keepLastRun` fallback storage to avoid shared temp folders and symlinks.
- New for add-on packages: `LogSpyFormBody` in `package:logspy/integration.dart`, for the body of a multipart form.
- Added author branding, portfolio, GitHub, and LinkedIn links to the README, docs, and demo/docs website footers.

## 1.1.2 - 2026-12-25

- Added detailed SVG architecture, capture pipeline, wire lifecycle, integrations, remote control, redaction/security, and CLI/AI agent workflow diagrams plus additional panel and on-device viewer screenshots to the README and docs.

## 1.1.1 - 2026-12-23

- New pictures and clips in the README, all from the current version and in full colour. The code is the same as 1.1.0.
- A clearer description on pub.dev.

## 1.1.0 - 2026-12-22

**New: control a device from the panel**

- Turn log tracking on and off for each device, or for every device shown. With `LogSpyTracking.onDemand` (`--dart-define=LOGSPY_TRACKING=on-demand`) a device connects and captures nothing until a tester turns tracking on. The choice survives a restart.
- Start, save and cancel a recording from the panel, the on-device sheet or code: `LogSpy.startRecording()`, `saveRecording(note: ...)`, `cancelRecording()`.
- `LogSpy.addAction('Clear cache', ...)` gives testers a button in the panel and on the device.
- `LogSpy.identify('u_82', traits: {...})` shows who uses each device.
- Type `/help` in the panel's console for the commands. `LogSpyConfig(remoteControl: false)` turns control off.

**New: capture**

- Secrets in request and response bodies and in URLs are replaced with `<redacted>`, **on by default** for names such as `password`, `token` and `client_secret`. Change them with `redactBodyKeys` and `redactQueryParams`, or pass your own `redactor`. Only LOGSPY's copy changes.
- `LogSpyWebSocketChannel` records WebSocket messages.
- `keepLastRun` (`--dart-define=LOGSPY_KEEP_LAST_RUN=true`) keeps the end of each run on the device, so its logs can be uploaded after a crash: `LogSpy.lastRun`, `uploadLastRun`, `discardLastRun`.
- The viewer's Network tab exports a HAR file.

**New: make the on-device UI yours**

- `LogSpyConfig(ui: LogSpyUi(...))` changes the colours, corners, fonts, title, logo, button, tabs, menu items and every text. `LogSpy.setUi(...)` changes them while the app runs.
- `LogSpyTheme.light()`, `LogSpyTheme.fromColorScheme(...)` and `LogSpyUi(followAppTheme: true)`.
- `LogSpyStrings` translates everything, right to left too. The example has a full Persian translation.
- Open the viewer with a keyboard shortcut or by holding two fingers, with or without the button.
- `LogSpyViewer` shows the viewer on a screen of your own.
- The example app has ten looks to copy, under **Customize LOGSPY**.

**New: command line and AI agents**

- New package `logspy_cli`: `logspy devices`, `logs`, `network`, `errors`, `track`, `record`, `run`, `recordings`, `report` and more, with `--json` for scripts.
- `logspy_mcp` can turn tracking on, record and run actions when started with `--allow-control`.

## 1.0.0 - 2026-12-22

First stable release. No breaking change until `2.0.0`.

**Breaking, for add-on packages only**

- `LogSpyIntegration.log` takes `String? source` in place of `bool fromTalker`, and `LogSpyNetworkCall.entry` is internal. Apps are not affected. See `MIGRATION.md`.

**Security and privacy**

- A server written as `https://` or `wss://` now uses TLS when `ssl` is not set. Before, the scheme was dropped and the device connected in plain text.
- `redactHeaders` names match in any case. Before, a name with a capital letter was not redacted.
- `LogSpy.pause()` no longer lets through lines printed just before `resume()`, or the response of a request that was already running.

**Fixes**

- Fixed a stack overflow when an app or package wrapped `debugPrint` after LOGSPY started.
- `await LogSpy.run(...)` completes when the body throws. Before, it never did.
- Memory stays bounded when an app loads many large bodies or prints a box that never closes.
- `LogSpyHttpClient` keeps the final URL after redirects and `detachSocket` on the response.
- A panel that reconnects gets everything it missed, including updates to the last request it saw.
- A request is no longer missed because an earlier one to the same address did not use `dart:io`.
- A `print` is no longer dropped because a recent `debugPrint` contained the same words.

**Viewer and recordings**

- The system back button closes the viewer and its sheets before it reaches the app's pages.
- A recording upload removes only what it sent. Lines logged during the upload go into the next recording, and system info stays.
- The viewer's filter chips and actions no longer overlap on phones.

**Setup**

- `logspy:setup` no longer adds `NSAllowsLocalNetworking` when `NSAllowsArbitraryLoads` is on. The two together made iOS and macOS block the app's own plain `http` requests.
- `logspy:setup` reads single-quoted, placeholder and resource values in Android manifests, and no longer adds a duplicate attribute or permission.
- `logspy:setup` adds `tools:replace` to the debug and profile manifests when the main manifest sets `usesCleartextTraffic`.

**Web**

- WASM-ready. App and device facts are read from the browser, without plugins that need `dart:io`.
- Tested live in Chrome, as JS and as WASM, next to Android, iOS, macOS, Windows and Linux.

## 1.0.0-beta.1

First public beta.

- `LogSpy.run` (with an optional `runZonedGuarded`-style `onError`), `LogSpy.init` and `LogSpy.zoneSpecification` start LOGSPY from `--dart-define` flags (`LOGSPY_ENABLED`, `LOGSPY_SERVER`, `LOGSPY_PROJECT`, `LOGSPY_SSL`, `LOGSPY_SECRET`, `LOGSPY_TITLE`). Off unless enabled.
- Console: `print`, `debugPrint` and `LogSpy.log`, each line once. Box-drawn logs are grouped and ANSI colours removed.
- Errors: chained `FlutterError.onError` and `PlatformDispatcher.onError`, re-checked after the first frame so Crashlytics and others keep working. Uncaught async errors are also caught in LOGSPY's zone, which covers the web. Each error is recorded once, even when Sentry passes it through again.
- Network: `HttpClient` capture on native platforms (covers `http`, Dio's default adapter and `Image.network`), `LogSpyHttpClient` for every platform, header redaction, 2 MB body limit, cURL export.
- Navigation: `LogSpy.navigatorObserver` records pages, dialogs and sheets for the panel's Routing tab.
- System and app storage (`SharedPreferences`) for the panel.
- On-device viewer from `LogSpy.overlay`: floating button, Console, Network, Routes, Errors, Storage and System tabs, search, filters, copy and export.
- Recordings: upload the session with a note to the server's recordings page.
- `dart run logspy:setup` edits Android, iOS and macOS files; `dart run logspy:doctor` checks the server, WebSocket, CORS and platform files.
- `package:logspy/integration.dart` for add-ons such as `logspy_dio` and `logspy_talker`.
- Android, iOS, web, macOS, Windows and Linux.
- LOGSPY still imports `package:flutter/material.dart` so it works on Flutter 3.27 and later; the move to `material_ui` will come with a later minimum-version bump.
