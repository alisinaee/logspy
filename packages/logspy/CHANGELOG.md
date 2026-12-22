# Changelog

All LOGSPY packages share one version. Breaking changes are listed in
[MIGRATION.md](https://github.com/alisinaee/logspy/blob/main/MIGRATION.md).

## Unreleased

First stable release. No breaking change until `2.0.0`.

@@CORE@@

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
