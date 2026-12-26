<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/logspy-wordmark.svg" alt="LOGSPY" width="320">
</p>

<p align="center">
  <b>Remote debugging for Flutter.</b><br>
  Console, errors, network calls and navigation from any device, live in your browser.
</p>

<p align="center">
  <a href="https://pub.dev/packages/logspy"><img src="https://img.shields.io/pub/v/logspy?label=pub&color=8B5CF6" alt="pub version"></a>
  <a href="https://pub.dev/packages/logspy/score"><img src="https://img.shields.io/pub/points/logspy" alt="pub points"></a>
  <a href="https://pub.dev/packages/logspy/score"><img src="https://img.shields.io/pub/likes/logspy" alt="pub likes"></a>
  <a href="https://pub.dev/packages/logspy/score"><img src="https://img.shields.io/pub/dm/logspy?color=8B5CF6" alt="pub monthly downloads"></a>
  <a href="https://github.com/alisinaee/logspy"><img src="https://img.shields.io/github/stars/alisinaee/logspy?style=flat&color=8B5CF6" alt="GitHub stars"></a>
  <a href="https://github.com/alisinaee/logspy/actions/workflows/ci.yml"><img src="https://github.com/alisinaee/logspy/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/platforms-android%20%7C%20ios%20%7C%20web%20%7C%20macos%20%7C%20windows%20%7C%20linux-blue" alt="platforms">
  <a href="https://github.com/alisinaee/logspy/blob/main/LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT license"></a>
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/demo.gif" alt="A shop app on a phone next to the LOGSPY panel. Taps on the phone appear in the panel as logs, a network request and an error with its stack trace" width="720">
</p>

<p align="center">
  <b><a href="https://alisinaee.github.io/logspy/">Try the live demo</a></b>
  &nbsp;&middot;&nbsp;
  <b><a href="https://alisinaee.github.io/logspy/play.html?device=iphone&tour=1">Guided feature tour</a></b>
  &nbsp;&middot;&nbsp;
  <b><a href="https://alisinaee.github.io/logspy/docs/">Documentation</a></b>
</p>

<p align="center">
  Pick a phone, tap around, and watch every log, request and error arrive in the panel.
</p>

<p align="center">
  <sub>Built by <b>Ali Sinaee</b> &nbsp;&middot;&nbsp; <a href="https://alisinaee.github.io">Portfolio</a> &nbsp;&middot;&nbsp; <a href="https://github.com/alisinaee">GitHub</a> &nbsp;&middot;&nbsp; <a href="https://www.linkedin.com/in/alisinaee/">LinkedIn</a></sub>
</p>

> **Stable.** The public API follows [semantic versioning](https://semver.org): no breaking changes before `2.0.0`. Coming from a beta? Read [MIGRATION.md](https://github.com/alisinaee/logspy/blob/main/MIGRATION.md).

A tester's phone shows a red screen. With LOGSPY you open a link on your laptop and see what the app logged, which request failed and with what body, and which screens the tester went through, while it happens. No cable, no `adb logcat`, no "can you send me a screenshot".

## Contents

- [Features](#features)
- [How LOGSPY compares](#how-logspy-compares)
- [Platforms](#platforms)
- [Packages](#packages)
- [Quick start](#quick-start)
- [How it works](#how-it-works)
- [Platform setup](#platform-setup)
- [Works with Dio, Talker, Sentry and friends](#works-with-dio-talker-sentry-and-friends)
- [Configuration](#configuration)
- [Admin panel](#admin-panel)
- [Control a device](#control-a-device)
- [On-device viewer](#on-device-viewer)
- [Command line](#command-line)
- [AI agents](#ai-agents)
- [Security and privacy](#security-and-privacy)
- [Versioning](#versioning)
- [Troubleshooting](#troubleshooting)
- [Repository map](#repository-map)
- [Author](#author)
- [Contributing and license](#contributing-and-license)

## Features

<table>
  <tr>
    <td width="50%" valign="top"><a href="https://github.com/alisinaee/logspy/blob/main/docs/remote-control.md"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/many-devices.gif" alt="Every device in one list" width="100%"></a><br><b>Every device in one list</b><br>See who uses each device. Switch log tracking on only where you need it.</td>
    <td width="50%" valign="top"><a href="https://github.com/alisinaee/logspy/blob/main/docs/recordings.md"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/recording.gif" alt="Record a bug" width="100%"></a><br><b>Record a bug</b><br>Start, reproduce, save with a note. The team replays it later.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><a href="https://github.com/alisinaee/logspy/blob/main/docs/features.md#console"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/console.gif" alt="Live console" width="100%"></a><br><b>Live console</b><br>Logs and errors as they happen. Maps and lists expand.</td>
    <td width="50%" valign="top"><a href="https://github.com/alisinaee/logspy/blob/main/docs/integrations.md"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/network.gif" alt="Every request" width="100%"></a><br><b>Every request</b><br>Headers, bodies, timing. Copy as cURL, export as HAR.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><a href="https://github.com/alisinaee/logspy/blob/main/docs/features.md#screens"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/routes.gif" alt="Screens timeline" width="100%"></a><br><b>Screens timeline</b><br>Which pages, dialogs and sheets the user went through.</td>
    <td width="50%" valign="top"><a href="https://github.com/alisinaee/logspy/blob/main/docs/remote-control.md#run-actions-in-the-app"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/actions.gif" alt="Buttons for testers" width="100%"></a><br><b>Buttons for testers</b><br>Let testers clear the cache or open a page from the panel.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><a href="https://github.com/alisinaee/logspy/blob/main/docs/viewer.md"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/viewer.gif" alt="Viewer on the phone" width="100%"></a><br><b>Viewer on the phone</b><br>The same logs on the device, no laptop needed.</td>
    <td width="50%" valign="top"><a href="https://github.com/alisinaee/logspy/blob/main/docs/customization.md"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/customize.gif" alt="Your own look" width="100%"></a><br><b>Your own look</b><br>Colours, texts, languages, extra tabs and menu items.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><a href="https://github.com/alisinaee/logspy/blob/main/docs/features.md#errors"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/errors.gif" alt="Errors and stack traces" width="100%"></a><br><b>Errors &amp; stack traces</b><br>Flutter errors and uncaught async errors with full stack traces.</td>
    <td width="50%" valign="top"><a href="https://github.com/alisinaee/logspy/blob/main/docs/features.md#storage-and-system"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/storage.gif" alt="Storage and system details" width="100%"></a><br><b>Storage &amp; system</b><br>Inspect SharedPreferences, device specs, OS and screen metrics live.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><a href="https://github.com/alisinaee/logspy/blob/main/docs/cli.md"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/cli.gif" alt="Command line" width="100%"></a><br><b>Command line</b><br>Read, control and wait for devices from a terminal or a script.</td>
    <td width="50%" valign="top"><a href="https://github.com/alisinaee/logspy/blob/main/docs/agents.md"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/ai-agents.gif" alt="AI agents" width="100%"></a><br><b>AI agents</b><br>Claude Code, Codex and Cursor find the bug and write the report.</td>
  </tr>
</table>

Also: storage and system details, WebSocket messages, logs from a run that crashed, [settings changed from the server](https://github.com/alisinaee/logspy/blob/main/docs/admin-panel.md) with history and rollback, [LOGSPY Lab](https://github.com/alisinaee/logspy/blob/main/docs/lab.md) to test them, and secrets hidden before anything is sent. [All features, with clips](https://github.com/alisinaee/logspy/blob/main/docs/features.md).

And the rules it never breaks: **off unless you turn it on**, never in the way of Sentry, Crashlytics, Talker or Dio, and never crashes your app.

## How LOGSPY compares

| Capability | LOGSPY | On-device inspectors (Alice / Chucker) | Talker | Proxy tools (Charles / Proxyman) | Flutter DevTools |
| --- | :---: | :---: | :---: | :---: | :---: |
| Remote browser panel (no USB cable) | ✓ | – | – | – | – |
| On-device viewer | ✓ | ✓ | ✓ | – | – |
| No MITM SSL certificate setup | ✓ | ✓ | ✓ | – | ✓ |
| Multi-device fleet & bug recordings | ✓ | – | – | – | – |
| Console, HTTP, routes & storage in one place | ✓ | HTTP only | Logs / HTTP | HTTP only | Separate tabs |
| AI agent MCP server & CLI | ✓ | – | – | – | – |

Already using Talker? Keep it — attach [`logspy_talker`](https://pub.dev/packages/logspy_talker) to stream Talker logs, errors, and HTTP entries alongside your existing observers.

## Platforms

|                        | Android | iOS | Web | macOS | Windows | Linux |
| ---------------------- | :-----: | :-: | :-: | :---: | :-----: | :---: |
| Console and errors     |    ✓    |  ✓  |  ✓  |   ✓   |    ✓    |   ✓   |
| Dio and `http`         |    ✓    |  ✓  |  ✓  |   ✓   |    ✓    |   ✓   |
| `HttpClient`, images¹  |    ✓    |  ✓  |  –  |   ✓   |    ✓    |   ✓   |
| Navigation             |    ✓    |  ✓  |  ✓  |   ✓   |    ✓    |   ✓   |
| Storage and system     |    ✓    |  ✓  |  ✓  |   ✓   |    ✓    |   ✓   |
| On-device viewer       |    ✓    |  ✓  |  ✓  |   ✓   |    ✓    |   ✓   |
| Recordings²            |    ✓    |  ✓  |  ✓  |   ✓   |    ✓    |   ✓   |

¹ On the web there is no `dart:io`; requests made through Dio or `LogSpyHttpClient` are still recorded.
² Recordings are compressed on native platforms and sent as plain JSON on the web.

The panel's element inspector and code runner are not available: Flutter draws to a canvas and Dart does not evaluate code at runtime.

## Packages

| Package | Version | What it is |
| ------- | ------- | ---------- |
| [`logspy`](https://pub.dev/packages/logspy) | [![pub](https://img.shields.io/pub/v/logspy?include_prereleases)](https://pub.dev/packages/logspy) | The SDK. Console, errors, network, navigation, viewer, recordings. |
| [`logspy_dio`](https://pub.dev/packages/logspy_dio) | [![pub](https://img.shields.io/pub/v/logspy_dio?include_prereleases)](https://pub.dev/packages/logspy_dio) | A read-only Dio interceptor. |
| [`logspy_talker`](https://pub.dev/packages/logspy_talker) | [![pub](https://img.shields.io/pub/v/logspy_talker?include_prereleases)](https://pub.dev/packages/logspy_talker) | Sends Talker logs to LOGSPY, keeps your Talker setup as is. |
| [`logspy_mcp`](https://pub.dev/packages/logspy_mcp) | [![pub](https://img.shields.io/pub/v/logspy_mcp?include_prereleases)](https://pub.dev/packages/logspy_mcp) | An MCP server so AI agents can read a running app, and control it if you allow it. |
| [`logspy_cli`](https://pub.dev/packages/logspy_cli) | [![pub](https://img.shields.io/pub/v/logspy_cli?include_prereleases)](https://pub.dev/packages/logspy_cli) | The `logspy` command for terminals, scripts and agents. |

All packages share one version number and are released together.

## Quick start

### On the device, no server

**1. Add the package** and let it set up the platform files:

```bash
flutter pub add logspy
dart run logspy:setup
```

`setup` shows each change and asks before writing. See [Platform setup](#platform-setup).

**2. Wire it in** with three lines:

```dart
import 'package:logspy/logspy.dart';

void main() => LogSpy.run(() => runApp(const MyApp()));

// In MyApp:
MaterialApp(
  builder: LogSpy.overlay,                        // floating button and viewer
  navigatorObservers: [LogSpy.navigatorObserver], // navigation timeline
  // ...
);
```

**3. Run with LOGSPY on:**

```bash
flutter run --dart-define=LOGSPY_ENABLED=true
```

Tap the floating **LS** button, then **View logs**. Console, errors, requests and screens are there, and nothing leaves the device.

### Live in your browser

**4. Run a server** on a machine the phone can reach (your laptop is fine):

```bash
docker run -d --restart=always -p 6752:6752 --name logspy ghcr.io/alisinaee/logspy-server:latest
```

The LOGSPY server shows everything LOGSPY sends, with Flutter device icons, a System tab and app storage. To build it yourself, see [the server folder](https://github.com/alisinaee/logspy/tree/main/server).

**5. Add its address.** Use your computer's LAN address, not `localhost`, on a phone:

```bash
flutter run --dart-define=LOGSPY_ENABLED=true --dart-define=LOGSPY_SERVER=192.168.1.20:6752
```

**6. Open the panel** at `http://192.168.1.20:6752`, pick your device, and watch the logs arrive. The floating button also has a direct link to the device.

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/panel-console.png" alt="The web panel showing a device's console with logs, warnings and errors" width="760">
</p>

<table>
  <tr>
    <td width="50%" align="center" valign="top"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/panel-devices.png" alt="LOGSPY web panel Devices fleet view with search, bulk tracking switches, recording buttons and device cards" width="100%"><br><sub><b>Fleet devices</b> — search users, toggle tracking on demand, record or jump in</sub></td>
    <td width="50%" align="center" valign="top"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/panel-network.png" alt="LOGSPY web panel Network tab showing captured GET 200, 404 and POST 201 HTTP requests with timing and filters" width="100%"><br><sub><b>Network inspector</b> — status, headers, bodies, timing, cURL &amp; HAR</sub></td>
  </tr>
</table>

Without `LOGSPY_ENABLED=true` LOGSPY is off: no hooks, no socket, no button. Your release builds stay exactly as they were.

> If `main` calls `WidgetsFlutterBinding.ensureInitialized()`, call it **inside** `LogSpy.run`. Taps and other events run in the zone where the binding was created, so `print()` calls from them are captured only when that zone is LOGSPY's. `debugPrint`, `LogSpy.log` and Talker are captured either way.

> Check everything at once with `dart run logspy:doctor --server 192.168.1.20:6752`.

## How it works

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/architecture.svg" alt="LOGSPY end-to-end architecture: Flutter app hooks, companion packages, on-device redaction, and ring buffer connect over WebSocket and HTTP upload to the self-hosted server, which feeds the browser panel, logspy_cli, and logspy_mcp" width="840">
</p>

`LogSpy.run` adds light hooks: a zone `print` handler, a wrapper around `debugPrint`, chained `FlutterError.onError` and `PlatformDispatcher.onError` handlers, and `HttpOverrides` on native platforms. Each hook calls whatever was there before it, so other tools keep working.

### Capture, deduplication & memory caps

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/capture-pipeline.svg" alt="LOGSPY capture pipeline showing all 6 capture sources, handler chaining, frame-1 and 5-second hook self-healing, deduplication rules, on-device redaction, and bounded memory buffers" width="840">
</p>

Because a single event can arrive through more than one path (for example `debugPrint` also writes to `print`, Talker logs to its stream and prints, and Dio runs on top of `dart:io`), LOGSPY deduplicates lines and claims in-flight requests before storing them. Secrets are redacted on the device before items enter any bounded buffer: `5,000` messages (`24 MB`) for late-join socket replay, `2,000` logs / `1,000` requests / `500` routes for the on-device viewer, `5,000` items (`40 MB`) for recordings, and `500` disk-persisted items when `keepLastRun` is enabled.

### Connection, heartbeat & late-join history flush

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/connection-lifecycle.svg" alt="LOGSPY wire lifecycle sequence chart: waiting for WidgetsFlutterBinding, POST room create, WebSocket join, 5-second ping/pong heartbeat with 2s to 30s reconnect backoff, late-join debugger-online history flush, and on-demand atom-detail expansion" width="840">
</p>

The app creates a room on the server (`POST /api/v1/room/create`) and joins it over a WebSocket (`forceCreate=true` recovers transparently after a server restart). Messages are buffered on the device until a debugger opens the room and sends `debugger-online`, flushing everything captured before you looked. Expandable maps and lists are sent as compact previews and resolved lazily via `atom-detail`. Recordings upload separately over `POST /api/v1/log/upload`.

## Platform setup

`dart run logspy:setup` makes these changes. It shows them first, asks before writing, and changes nothing on a second run. `--check` only reports, `--yes` skips the question.

| Platform | What changes |
| -------- | ------------ |
| Android | `INTERNET` permission in the main manifest. Plain `http` to your server allowed in **debug and profile** manifests only. |
| iOS | `NSLocalNetworkUsageDescription` and `NSAllowsLocalNetworking` in `Info.plist`. A per-host exception only for a named host over `http`. |
| macOS | `com.apple.security.network.client` in both entitlement files, and the same `Info.plist` keys as iOS. |
| Web | Nothing. If the app is served over `https`, the server must use `https` too. |
| Windows, Linux | Nothing. |

<details>
<summary>Android by hand</summary>

`android/app/src/main/AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.INTERNET"/>
```

`android/app/src/debug/AndroidManifest.xml` and `android/app/src/profile/AndroidManifest.xml`:

```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-permission android:name="android.permission.INTERNET"/>
    <application android:usesCleartextTraffic="true"/>
</manifest>
```

</details>

<details>
<summary>iOS and macOS by hand</summary>

`ios/Runner/Info.plist` (and `macos/Runner/Info.plist`):

```xml
<key>NSLocalNetworkUsageDescription</key>
<string>Connects to the LOGSPY debug server on your network.</string>
<key>NSAppTransportSecurity</key>
<dict>
    <key>NSAllowsLocalNetworking</key>
    <true/>
</dict>
```

`macos/Runner/DebugProfile.entitlements` and `macos/Runner/Release.entitlements`:

```xml
<key>com.apple.security.network.client</key>
<true/>
```

</details>

## Works with Dio, Talker, Sentry and friends

LOGSPY only watches. It never changes a request, a response or a log line, and every hook passes everything on to the handler that was there before.

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/integrations-chaining.svg" alt="Safe nesting order with LogSpy.run outermost around Sentry, WidgetsFlutterBinding.ensureInitialized, and runApp; Dio and package:http request claim deduplication; and Talker stream listener coexistence" width="840">
</p>

### Dio

```bash
flutter pub add logspy_dio
```

```dart
dio.interceptors.add(LogSpyDioInterceptor()); // add it last
```

Added last, it sees the request as your other interceptors left it. Retries show as separate rows.

### `package:http`

```dart
final client = LogSpyHttpClient(http.Client());
```

On native platforms plain `http` calls are recorded anyway through `HttpClient`; the wrapper adds the web, and request bodies on every platform. A request is never recorded twice.

### Talker

```bash
flutter pub add logspy_talker
```

```dart
final talker = Talker();
LogSpyTalker.attach(talker);
```

LOGSPY listens to `talker.stream`, so your own `TalkerObserver` stays in place. Talker's printed copy of each line is dropped, so every line shows once. Riverpod and Bloc logs that go through `talker_riverpod_logger` or `talker_bloc_logger` arrive the same way.

### Sentry

Put `LogSpy.run` outermost and Sentry inside:

```dart
void main() => LogSpy.run(() async {
      await SentryFlutter.init(
        (options) => options.dsn = '...',
        appRunner: () => runApp(const MyApp()),
      );
    });
```

LOGSPY never calls `WidgetsFlutterBinding.ensureInitialized()` itself, so it causes no zone mismatch. On Android, iOS and desktop, errors reach both. `LogSpy.debugLink` is handy as a Sentry tag.

On the web, Flutter has no `PlatformDispatcher.onError`, and Sentry catches uncaught async errors only when it starts in the root zone. With LOGSPY outermost, hand those errors to Sentry with `onError`:

```dart
void main() => LogSpy.run(
      () => SentryFlutter.init((o) => o.dsn = '...', appRunner: () => runApp(const MyApp())),
      onError: (error, stack) => Sentry.captureException(error, stackTrace: stack),
    );
```

`onError` works like the second argument of `runZonedGuarded`, with LOGSPY on or off.

### Crashlytics

Crashlytics replaces `FlutterError.onError` without calling the previous handler. LOGSPY checks its hooks after the first frame and again five seconds later, and wraps the new handler so both receive every error.

### Your own zone

If the app already runs in `runZonedGuarded`, use `init` and merge the zone specification:

```dart
void main() {
  LogSpy.init();
  runZonedGuarded(
    () => runApp(const MyApp()),
    (error, stack) => myReporter(error, stack),
    zoneSpecification: LogSpy.zoneSpecification,
  );
}
```

### Routers and builders

- **go_router:** `GoRouter(observers: [LogSpy.navigatorObserver], ...)`. Before version 17, shells and tabs need [their own observers](https://github.com/alisinaee/logspy/blob/main/docs/integrations.md#routers-and-builders).
- **auto_route:** `routerConfig: router.config(navigatorObservers: () => [LogSpy.createNavigatorObserver()])`.
- **Nested navigators:** one observer per navigator: `LogSpy.createNavigatorObserver()`.
- **An existing `builder`:** `builder: LogSpy.wrapBuilder((context, child) => MyShell(child: child!))`.

## Configuration

### Build flags

| Flag | Default | Meaning |
| ---- | ------- | ------- |
| `LOGSPY_ENABLED` | `false` | Turns LOGSPY on. |
| `LOGSPY_SERVER` | – | `host[:port]`, or `host[:port]/path` behind a reverse proxy. `https://` in front turns TLS on. Without it LOGSPY runs on the device only. |
| `LOGSPY_PROJECT` | `default` | Groups devices in the panel. |
| `LOGSPY_SSL` | auto | `true` for `https`/`wss`. Auto: on when the server starts with `https://`, and for web pages served over `https`. |
| `LOGSPY_SECRET` | – | The panel asks for it before opening the device. |
| `LOGSPY_TITLE` | – | Label in the panel's device list. |
| `LOGSPY_TRACKING` | `always` | `on-demand`: capture nothing until a tester turns tracking on. |
| `LOGSPY_KEEP_LAST_RUN` | `false` | Keep the end of each run, so its logs can be uploaded after a crash. |

Keep them in a file and pass `--dart-define-from-file=logspy.json`.

### In code

```dart
LogSpy.run(
  () => runApp(const MyApp()),
  config: LogSpyConfig.fromEnvironment(
    timeZone: LogSpyTimeZone.utc,
    capture: const LogSpyCapture(
      ignoreUrls: ['/health'],
      redactHeaders: {...LogSpyCapture.defaultRedactedHeaders, 'x-session'},
    ),
  ),
);
```

| `LogSpyConfig` field | Default | Meaning |
| -------------------- | ------- | ------- |
| `enabled`, `server`, `project`, `ssl`, `secret`, `title` | from flags | As above. |
| `timeZone` | `LogSpyTimeZone.local` | Times on the device. `utc` or `LogSpyTimeZone.fixed(offset, label)`. |
| `theme` | LOGSPY dark | `LogSpyTheme.dark(accent: ...)` for the on-device UI. |
| `ui` | `null` | Button, tabs, menu, texts and more. See [Customize the UI](https://github.com/alisinaee/logspy/blob/main/docs/customization.md). |
| `capture` | everything | See below. |
| `showFloatingButton` | `true` | Hide it and open the viewer with `LogSpy.openViewer()`. |
| `tracking`, `keepLastRun` | from flags | As above. |
| `remoteControl` | `true` | When false, the panel, the command line and agents can only read. |

| `LogSpyCapture` field | Default | Meaning |
| --------------------- | ------- | ------- |
| `print`, `debugPrint`, `errors`, `network`, `routes`, `storage` | `true` | Turn each source off. |
| `ioHttpClient` | `true` | Record `HttpClient` on native platforms. |
| `redactHeaders` | auth, cookie, API key, CSRF and session headers | Shown as `<redacted>`. |
| `redactBodyKeys`, `redactQueryParams` | `password`, `token`, `secret`, `jwt`, `session_id`, `csrf_token`, `otp`, `pin`, `cvv` and similar | Shown as `<redacted>` in bodies, URLs, route paths, errors and stored values. |
| `redactor` | none | Your own function for bodies, WebSocket messages and stored values. |
| `maxBodyBytes` | 2 MB | Larger bodies are not kept. |
| `ignoreUrls` | none | Requests whose URL contains any of these are skipped. |

### At runtime

```dart
LogSpy.log('Checkout', level: LogSpyLevel.info, data: cart.toJson(), tag: 'cart');
LogSpy.isEnabled;     // is LOGSPY on?
LogSpy.connection;    // ValueListenable<LogSpyConnection>
LogSpy.debugLink;     // the panel link for this device
LogSpy.openViewer();  // open the on-device viewer
LogSpy.pause();       // stop capturing, for example on a card screen
LogSpy.resume();
```

Every setting is in [Configuration](https://github.com/alisinaee/logspy/blob/main/docs/configuration.md).

### From the server

The server's Settings page (`/#/settings`) changes what apps capture, hide and show, without a new build. What the app's own code limits, the panel cannot open. Everything else the panel decides. [LOGSPY Lab](https://github.com/alisinaee/logspy/blob/main/docs/lab.md) shows what a device would send before you publish. To keep the app's code free of settings, see [Set up with no settings in code](https://github.com/alisinaee/logspy/blob/main/docs/admin-panel.md#set-up-with-no-settings-in-code). This is available since 1.2.0.

## Admin panel

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/demo/public/media/admin-overview.webp" alt="The admin panel's Overview page with figures, a chart of errors and failed requests, and the issues that need attention" width="840">
</p>

The server's web panel has an Overview, Issues, Devices, Recordings, Settings and Lab. Switch [reports](https://github.com/alisinaee/logspy/blob/main/docs/reports.md) on and errors and failed requests are kept and grouped into issues, on your own server. They are off by default, and need a newer server and a LOGSPY newer than 1.2.0 in the app. See [Admin Panel](https://github.com/alisinaee/logspy/blob/main/docs/admin-panel.md), or try the [live demo](https://alisinaee.github.io/logspy/panel/#/overview).

## Control a device

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/remote-control-flow.svg" alt="On-demand fleet tracking persisted across restarts, manual bug recordings and keepLastRun crash recovery uploads, whitelisted app actions, and authority precedence where LogSpy.pause always wins" width="840">
</p>

With many test devices, let them stay silent and switch on the one you need:

```bash
flutter run --dart-define-from-file=logspy.json --dart-define=LOGSPY_TRACKING=on-demand
```

```dart
LogSpy.identify('u_82', traits: {'plan': 'pro'});        // who uses this device
LogSpy.addAction('Clear cache', () => cache.clear());    // a button for testers
```

In the panel, switch **Tracking** on for a device, start a recording, reproduce the bug and save it with a note. The app keeps the last word: `LogSpy.pause()` always wins, and `remoteControl: false` turns control off. See [Track, record and act](https://github.com/alisinaee/logspy/blob/main/docs/remote-control.md).

## On-device viewer

The floating button shows the connection state and the error count. Drag it to either edge. Tap it to copy the panel link, open the viewer, change what is kept, or upload a recording.

The viewer has Console, Network, Routes, Errors, Storage and System tabs, with search and filters. Copy a request as cURL, copy a request with its response, or export everything as a text file. It is dark by default. You can [change its colours, texts, button, tabs and menu](https://github.com/alisinaee/logspy/blob/main/docs/customization.md), or let it follow your app's theme.

<table>
  <tr>
    <td align="center"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/app-button.png" alt="Flutter app showing the floating violet LS debug button with green online status dot" width="215"><br><sub>Floating LS button</sub></td>
    <td align="center"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/viewer-console.png" alt="On-device viewer Console tab" width="215"><br><sub>Console</sub></td>
    <td align="center"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/viewer-errors.png" alt="On-device viewer Errors tab showing uncaught exceptions with expanded stack traces" width="215"><br><sub>Errors &amp; stack traces</sub></td>
  </tr>
</table>

<div align="center">
  <table>
    <tr>
      <td align="center"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/viewer-network.png" alt="On-device viewer Network tab with 200, 404 and 201 rows" width="215"><br><sub>Network</sub></td>
      <td align="center"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/viewer-request.png" alt="On-device viewer Request detail with the authorization header redacted" width="215"><br><sub>Request detail (redacted)</sub></td>
    </tr>
  </table>
</div>

## Command line

```bash
dart pub global activate logspy_cli
logspy use 192.168.1.20:6752
logspy devices
logspy track on u_82
logspy wait u_82 --error && logspy report u_82 --out bug.md
```

Every reading command has `--json`. `logspy settings` changes the server settings and `logspy lab run` tests them. See [Command line](https://github.com/alisinaee/logspy/blob/main/docs/cli.md).

## AI agents

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/cli-agent-workflow.svg" alt="Workflow showing logspy_cli and AI coding agents (Claude Code, Codex, Cursor) using logspy_mcp and three Agent Skills with read-only tools by default and opt-in --allow-control" width="840">
</p>

A coding agent can add LOGSPY to your app, find a bug on a real device, and write the report:

```bash
dart pub global activate logspy_cli
logspy use 192.168.1.20:6752
logspy agent install        # Claude Code, Codex or Cursor; shows every file first
```

- **Read-only by default.** `logspy agent install --allow-control` also lets it turn tracking on, record and run your app's actions.
- **Skills and MCP.** It installs three [Agent Skills](https://github.com/alisinaee/logspy/tree/main/skills) and the [`logspy_mcp`](https://pub.dev/packages/logspy_mcp) tools. [Set it up by hand](https://github.com/alisinaee/logspy/blob/main/docs/agents.md).
- **Docs for models.** [`llms.txt`](https://github.com/alisinaee/logspy/blob/main/llms.txt) indexes the docs, and [`llms-full.txt`](https://github.com/alisinaee/logspy/blob/main/llms-full.txt) has all of them in one file.

## Security and privacy

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/redaction-security.svg" alt="On-device redaction pipeline scrubbing headers, nested JSON/form/multipart/WebSocket bodies, URLs, routes, errors, and SharedPreferences before leaving the device, alongside release zero-hook gate and network auth boundaries" width="840">
</p>

- **What leaves the device:** log lines, request and response headers and bodies, route names, `SharedPreferences` values and device facts. They go only to the server you configure.
- **Redaction:** `Authorization`, `Cookie`, `Set-Cookie`, `Proxy-Authorization`, `X-Api-Key`, `X-Auth-Token`, `X-Access-Token`, `X-Csrf-Token`, `X-Xsrf-Token`, `X-Session-Token` and `X-Session-Id` are replaced with `<redacted>`. Add your own with `redactHeaders`. Passwords (including password-change fields), tokens, JWTs, cookies, session/CSRF tokens, OTP/PIN/CVV and private keys are replaced in JSON, form and multipart bodies, in URLs (including user-info passwords), in route paths, in console lines, in Flutter/uncaught errors and in stored values; custom `redactor` and `consoleRedactor` callbacks run last. Add rules for every device on the server's [Settings page](https://github.com/alisinaee/logspy/blob/main/docs/admin-panel.md) and test them in [LOGSPY Lab](https://github.com/alisinaee/logspy/blob/main/docs/lab.md).
- **Safe exports:** **Copy cURL** keeps redacted headers hidden, shell-quotes unusual HTTP methods and omits multipart filenames that contain path traversal or curl option characters.
- **Keep it out of store builds.** LOGSPY is off unless the flags are set. Set them only in debug, QA and internal builds.
- **Keep the server private.** Run it on your network or VPN behind TLS and the panel password. Use `LOGSPY_SECRET` to lock single devices. Full details in [Security and privacy](https://github.com/alisinaee/logspy/blob/main/docs/security.md).

## Versioning

LOGSPY follows [semantic versioning](https://semver.org) with pre-releases, the way Sentry and Dio do:

- `1.0.0` and later: stable. A breaking change only comes with a new major version, `2.0.0`, and is listed in `MIGRATION.md`.
- `x.y.0`: new features. `x.y.z`: fixes only.
- `x.y.0-beta.N` and `x.y.0-rc.N`: previews of the next release. You only get them when you ask for one by its full version.

All packages (`logspy`, `logspy_dio`, `logspy_talker`, `logspy_mcp`, `logspy_cli`) share one version, like Talker's packages. Use the same version for all of them, for example `logspy: ^1.0.0`.

## Troubleshooting

Start with `dart run logspy:doctor --server <host:port>`. It checks the server, the WebSocket, CORS for web and your platform files.

| Problem | Fix |
| ------- | --- |
| Nothing in the panel | Both flags set? `LOGSPY_ENABLED=true` and `LOGSPY_SERVER=host:port`, then a full restart (not hot reload). |
| Phone cannot reach the server | Use the computer's LAN address, not `localhost`. On the Android emulator use `10.0.2.2`. Same Wi-Fi, no client isolation. |
| Android: cleartext not permitted | Run `dart run logspy:setup`; it allows plain `http` in debug and profile builds. |
| iOS: nothing on a real device | Allow "Local Network" for the app in Settings → Privacy. `setup` adds the usage text. |
| macOS: connection refused at once | The sandbox needs `com.apple.security.network.client`; `setup` adds it. |
| Web: mixed content | An `https` page needs an `https` server: `LOGSPY_SSL=true` and TLS on the server. |
| Web: CORS error | The server must allow your page's origin. `doctor --origin` checks it. |
| Requests missing | Requests to the LOGSPY server itself and `ignoreUrls` are skipped. On the web, use Dio with `logspy_dio` or `LogSpyHttpClient`. |
| Every Talker line twice | Attach once with `LogSpyTalker.attach(talker)`; do not also print Talker logs yourself. |
| Errors stop arriving after a crash reporter starts | LOGSPY re-checks hooks after the first frame. Start the reporter before `runApp`, inside `LogSpy.run`. |

Still stuck? The viewer's System tab ends with LOGSPY's own messages, which say what it tried and what failed.

## Repository map

```text
logspy/
├── packages/
│   ├── logspy/              the SDK
│   │   ├── bin/             setup and doctor commands
│   │   └── lib/src/
│   │       ├── core/        LogSpy, config, runtime
│   │       ├── transport/   room, socket, heartbeat, history
│   │       ├── capture/     console, errors, network, routes, storage, system
│   │       ├── protocol/    messages and atoms
│   │       ├── format/      ANSI and box lines, redaction, cURL
│   │       ├── recording/   recording buffer and upload
│   │       ├── ui/          floating button and viewer
│   │       └── platform/    native and web parts
│   ├── logspy_dio/          Dio interceptor
│   ├── logspy_talker/       Talker bridge
│   ├── logspy_mcp/          MCP server for agents
│   └── logspy_cli/          the logspy command
├── example/                 one app, six platforms, with Dio, http, Talker and Sentry
├── docs/                    guides and diagrams
├── skills/                  Agent Skills: logspy-setup, logspy-debug, logspy-cli
├── tool/                    version sync and token generation
└── llms.txt, llms-full.txt  docs for models
```

## Support LOGSPY

If LOGSPY helps you debug faster, consider giving it a **like on [pub.dev](https://pub.dev/packages/logspy)** and a **star on [GitHub](https://github.com/alisinaee/logspy)** — it helps other Flutter developers discover the project.

You can also explore and like the companion packages: [`logspy_dio`](https://pub.dev/packages/logspy_dio), [`logspy_talker`](https://pub.dev/packages/logspy_talker), [`logspy_mcp`](https://pub.dev/packages/logspy_mcp), and [`logspy_cli`](https://pub.dev/packages/logspy_cli).

## Author

Created and maintained by **Ali Sinaee** — Senior Flutter Developer & AI-agent engineering (`MCP`, Claude Code, Codex).

<p>
  <a href="https://alisinaee.github.io"><img src="https://img.shields.io/badge/Website-alisinaee.github.io-8B5CF6?style=flat" alt="Website"></a>
  <a href="https://github.com/alisinaee"><img src="https://img.shields.io/badge/GitHub-alisinaee-181717?style=flat&logo=github&logoColor=white" alt="GitHub"></a>
  <a href="https://www.linkedin.com/in/alisinaee/"><img src="https://img.shields.io/badge/LinkedIn-Ali_Sinaee-0A66C2?style=flat" alt="LinkedIn"></a>
</p>

## Contributing and license

Issues and pull requests are welcome; start with [CONTRIBUTING.md](https://github.com/alisinaee/logspy/blob/main/CONTRIBUTING.md).

MIT © 2026-present [Ali Sinaee](https://alisinaee.github.io). See [LICENSE](https://github.com/alisinaee/logspy/blob/main/LICENSE).
