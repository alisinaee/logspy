<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/logspy-wordmark.svg" alt="LOGSPY" width="320">
</p>

<p align="center">
  <b>Remote debugging for Flutter.</b><br>
  A remote logger and network inspector: console, errors, network calls and navigation from any device, live in your browser.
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

A tester's phone shows a red screen. With LOGSPY you see what the app logged, which request failed and with what body, and which screens the tester went through, while it happens.

- Console, errors, requests and screens, live in your browser.
- The same on the phone, with no server.
- A tester uploads the logs from the phone to your server. The team replays them later, even with the phone off.
- No cable, no `adb logcat`, no proxy certificate.
- Secrets are hidden before anything leaves the device.
- Android, iOS, web, macOS, Windows and Linux.

<p align="center">
  <b><a href="https://alisinaee.github.io/logspy/">Try the live demo</a></b>
  &nbsp;&middot;&nbsp;
  <b><a href="https://alisinaee.github.io/logspy/play.html?device=iphone&tour=1">Guided feature tour</a></b>
  &nbsp;&middot;&nbsp;
  <b><a href="https://alisinaee.github.io/logspy/docs/">Documentation</a></b>
</p>

## Try it in two minutes

```bash
flutter pub add logspy
```

```dart
import 'package:logspy/logspy.dart';

void main() => LogSpy.run(() => runApp(const MyApp()));

// In MyApp:
MaterialApp(
  builder: LogSpy.overlay,                        // floating button and viewer
  navigatorObservers: [LogSpy.navigatorObserver], // screens timeline
  // ...
);
```

```bash
flutter run --dart-define=LOGSPY_ENABLED=true
```

Tap the floating **LS** button, then **View logs**. No server is needed and nothing is sent. Without that flag LOGSPY is off: no hooks, no socket, no button.

> Does `main` call `WidgetsFlutterBinding.ensureInitialized()`? Move it **inside** `LogSpy.run`, so `print()` lines are captured too.

## Watch it from your browser

On your computer, start the server. No Docker needed:

```bash
dart pub global activate logspy_cli
logspy server run
```

In your app's folder, let `setup` prepare the platform files. It shows each change and asks first:

```bash
dart run logspy:setup
```

`server run` printed the panel's address and a `flutter run` command for a phone on the same network. Run that command, open the panel and pick your device.

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/panel-console.png" alt="The web panel showing a device's console with logs, warnings and errors" width="760">
</p>

Prefer Docker, or want a server for the whole team?

```bash
docker run -d --restart=always -p 6752:6752 --name logspy ghcr.io/alisinaee/logspy-server:latest
```

Something does not connect? `dart run logspy:doctor --server <host:port>` says what to fix. See [Getting started](https://github.com/alisinaee/logspy/blob/main/docs/getting-started.md) and [Troubleshooting](https://github.com/alisinaee/logspy/blob/main/docs/troubleshooting.md).

---

<p align="center">
  <a href="#what-you-get">What you get</a> &middot; <a href="#screenshots">Screenshots</a> &middot; <a href="#how-it-works">How it works</a> &middot; <a href="#works-with-what-you-already-use">Integrations</a> &middot;
  <a href="#configuration">Configuration</a> &middot; <a href="#command-line-and-ai-agents">CLI and AI agents</a> &middot; <a href="#how-logspy-compares">Compare</a> &middot; <a href="#platforms">Platforms</a> &middot;
  <a href="#packages">Packages</a> &middot; <a href="#your-data-and-security">Security</a> &middot; <a href="#repository-map">Repository map</a> &middot; <a href="#learn-more">Learn more</a>
</p>

## What you get

<table>
  <tr>
    <td width="50%" valign="top">
      <a href="https://github.com/alisinaee/logspy/blob/main/docs/features.md"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/console.gif" alt="Log lines arriving in the panel" width="100%"></a><br>
      <b><a href="https://github.com/alisinaee/logspy/blob/main/docs/features.md">Console, errors and screens</a></b>
      <ul><li><code>print</code>, <code>debugPrint</code>, <code>LogSpy.log</code> and Talker lines. Maps and lists expand.</li><li>Flutter errors and uncaught errors with stack traces.</li><li>A map of the screens, dialogs and sheets the user went through, with replay (server 1.4.0 or newer).</li><li><code>SharedPreferences</code> values and device details.</li></ul>
    </td>
    <td width="50%" valign="top">
      <a href="https://github.com/alisinaee/logspy/blob/main/docs/integrations.md"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/network.gif" alt="A failed request opened in the panel and copied as cURL" width="100%"></a><br>
      <b><a href="https://github.com/alisinaee/logspy/blob/main/docs/integrations.md">Network</a></b>
      <ul><li>Headers, bodies, timing and status of every request.</li><li>Copy one as cURL, or export them as HAR.</li><li>WebSocket messages, for sockets you wrap in <code>LogSpyWebSocketChannel</code>.</li></ul>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <a href="https://github.com/alisinaee/logspy/blob/main/docs/recordings.md"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/recording.gif" alt="A recording started, saved with a note and opened again" width="100%"></a><br>
      <b><a href="https://github.com/alisinaee/logspy/blob/main/docs/recordings.md">Bug recordings</a></b>
      <ul><li>On the phone: <b>LS</b> button, <b>Upload logs</b>, write a note, <b>Upload</b>. Nothing to start before the bug, no cable, no panel open.</li><li>In the panel, the team replays it later, even with the phone off.</li><li>Or record just the bug: start, reproduce, save. After a crash, upload the last run (<code>keepLastRun</code>).</li></ul>
    </td>
    <td width="50%" valign="top">
      <a href="https://github.com/alisinaee/logspy/blob/main/docs/remote-control.md"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/many-devices.gif" alt="Many devices in the panel, with tracking switched on for some" width="100%"></a><br>
      <b><a href="https://github.com/alisinaee/logspy/blob/main/docs/remote-control.md">Many devices</a></b>
      <ul><li>One list of devices, with who uses each.</li><li>Tracking on demand: a device stays silent until you switch it on.</li><li>Your own buttons for testers, such as clearing a cache.</li></ul>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <a href="https://github.com/alisinaee/logspy/blob/main/docs/viewer.md"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/viewer.gif" alt="The on-device viewer with its tabs" width="100%"></a><br>
      <b><a href="https://github.com/alisinaee/logspy/blob/main/docs/viewer.md">On the phone</a></b>
      <ul><li>Six tabs with search and filters.</li><li>Copy and export, with no laptop.</li><li><a href="https://github.com/alisinaee/logspy/blob/main/docs/customization.md">Your own colours, texts, button, tabs and menu</a>.</li></ul>
    </td>
    <td width="50%" valign="top">
      <a href="https://github.com/alisinaee/logspy/blob/main/docs/admin-panel.md"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/demo/public/media/admin-overview.webp" alt="The admin panel's Overview page with figures, a chart of errors and failed requests, and issues" width="100%"></a><br>
      <b><a href="https://github.com/alisinaee/logspy/blob/main/docs/admin-panel.md">Server panel</a></b>
      <ul><li>Change what apps capture, hide and show without a new build, and <a href="https://github.com/alisinaee/logspy/blob/main/docs/lab.md">test it first</a>.</li><li><a href="https://github.com/alisinaee/logspy/blob/main/docs/reports.md">Reports</a>: errors and failed requests grouped into issues. Off by default.</li></ul>
    </td>
  </tr>
</table>

[All features, with more clips](https://github.com/alisinaee/logspy/blob/main/docs/features.md).

## Screenshots

The viewer on the phone:

<table>
  <tr>
    <td align="center" valign="top"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/viewer-console.png" alt="On-device viewer Console tab" width="200"><br><sub>Console</sub></td>
    <td align="center" valign="top"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/viewer-errors.png" alt="On-device viewer Errors tab with expanded stack traces" width="200"><br><sub>Errors</sub></td>
    <td align="center" valign="top"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/viewer-request.png" alt="On-device viewer request detail with the authorization header redacted" width="200"><br><sub>Request, with a hidden header</sub></td>
  </tr>
</table>

The web panel:

<table>
  <tr>
    <td align="center" valign="top"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/panel-devices.png" alt="Web panel device list with search, tracking switches and recording buttons" width="100%"><br><sub>Devices</sub></td>
    <td align="center" valign="top"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/panel-network.png" alt="Web panel Network tab with HTTP requests, status codes and timing" width="100%"><br><sub>Network</sub></td>
    <td align="center" valign="top"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/flow-map.png" alt="Web panel map of the user's path through the app's screens" width="100%"><br><sub>Screen flow map</sub></td>
  </tr>
</table>

## Upload from the phone, replay in the panel

The tester needs no cable and no open panel. [Recordings](https://github.com/alisinaee/logspy/blob/main/docs/recordings.md) has the steps.

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/upload-replay.svg" alt="A tester taps the LS button, Upload logs, writes a note and uploads to your server, also after a crash on the next start. Later the team opens it in the web panel, even with the phone off, and plays it step by step on the flow map" width="840">
</p>

## How it works

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/architecture.svg" alt="LOGSPY architecture: hooks in the Flutter app redact and buffer what happens, and send it to your server, which feeds the web panel, the command line and AI agents" width="840">
</p>

`LogSpy.run` adds light hooks for `print`, `debugPrint`, Flutter and uncaught errors, and, on native platforms, `HttpClient`. Each hook calls the handler that was there before. Secrets are replaced in LOGSPY's own copy, then the device keeps it in memory and, with a server set, sends it over a WebSocket. Your app's log lines are never changed, and its requests and responses are never changed, unless you set `allowNetworkMock: true`.

- **Duplicates.** One event can arrive twice: `debugPrint` also prints, Talker streams and prints, Dio runs on `HttpClient`. LOGSPY records it once. [How](https://github.com/alisinaee/logspy/blob/main/docs/integrations.md#how-logspy-stays-out-of-the-way).
- **Memory.** Every buffer has a limit and drops the oldest first. The viewer keeps 2,000 console lines, 1,000 requests and 500 route steps, and errors apart, up to 500. [All limits](https://github.com/alisinaee/logspy/blob/main/docs/configuration.md#memory-limits).
- **Late joining.** Open a device after the bug and you still see it. The device keeps the last 5,000 messages (about 24 MB of text) and sends them when the panel opens. [Protocol](https://github.com/alisinaee/logspy/blob/main/docs/protocol.md).

From the hooks to the buffers:

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/capture-pipeline.svg" alt="Capture pipeline: print, debugPrint, errors, HTTP, navigation and storage go through chained hooks, deduplication and on-device redaction into bounded buffers" width="840">
</p>

## Works with what you already use

**Dio** with [`logspy_dio`](https://pub.dev/packages/logspy_dio). Add it last, so it records the request as it leaves your app:

```dart
dio.interceptors.add(LogSpyDioInterceptor());
```

**`package:http`**. Native platforms record it anyway; the wrapper adds the web, and request bodies everywhere:

```dart
final client = LogSpyHttpClient(http.Client());
```

**Talker** with [`logspy_talker`](https://pub.dev/packages/logspy_talker). Your own `TalkerObserver` stays in place:

```dart
LogSpyTalker.attach(talker);
```

**Sentry**. Run both side by side, or point any official Sentry SDK DSN at your LOGSPY server (`http://<key>@<host>:6752/<project>`). Put `LogSpy.run` outermost and Sentry inside. On the web, also [pass uncaught errors on with `onError`](https://github.com/alisinaee/logspy/blob/main/docs/integrations.md#sentry):

```dart
void main() => LogSpy.run(() async {
      await SentryFlutter.init(
        (options) => options.dsn = '...',
        appRunner: () => runApp(const MyApp()),
      );
    });
```

[Integrations](https://github.com/alisinaee/logspy/blob/main/docs/integrations.md) also covers WebSockets, Riverpod, Bloc, Crashlytics, go_router, auto_route, an existing `builder` and your own `runZonedGuarded`.

## Configuration

Build flags, passed with `--dart-define`:

| Flag | Default | Meaning |
| ---- | ------- | ------- |
| `LOGSPY_ENABLED` | `false` | Turns LOGSPY on. |
| `LOGSPY_SERVER` | none | `host[:port]` of your server. Without it LOGSPY stays on the device. On the Android emulator use `10.0.2.2:6752`. |
| `LOGSPY_PROJECT` | `default` | Groups devices in the panel. |
| `LOGSPY_TRACKING` | `always` | `on-demand`: capture nothing until tracking is switched on. |
| `LOGSPY_SECRET` | none | The panel asks for it before it opens the device. |

You can keep them in a file and pass `--dart-define-from-file=logspy.json`. In code:

```dart
LogSpy.log('Checkout', data: cart.toJson(), tag: 'cart');
LogSpy.identify('u_82', traits: {'plan': 'pro'});     // who uses this device
LogSpy.addAction('Clear cache', () => cache.clear()); // a button for testers
LogSpy.pause();                                       // for example on a card screen
LogSpy.resume();
```

[Configuration](https://github.com/alisinaee/logspy/blob/main/docs/configuration.md) lists every flag, `LogSpyConfig` field and runtime call.

## Command line and AI agents

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/cli-agent-workflow.svg" alt="logspy_cli in a terminal and logspy_mcp in Claude Code, Codex or Cursor read live devices through your server; control tools need --allow-control" width="840">
</p>

The `logspy` command from [`logspy_cli`](https://pub.dev/packages/logspy_cli) does from a terminal what the panel does:

```bash
logspy use 192.168.1.20:6752
logspy devices
logspy wait u_82 --error && logspy report u_82 --out bug.md
```

Here `u_82` is the id given to `LogSpy.identify`; an address from `logspy devices` works too. See [Command line](https://github.com/alisinaee/logspy/blob/main/docs/cli.md).

Claude Code, Codex and Cursor can read the running app, find a bug and write the report:

```bash
logspy agent install        # shows every file first, then asks
```

It adds the [`logspy_mcp`](https://pub.dev/packages/logspy_mcp) tools and three [skills](https://github.com/alisinaee/logspy/tree/main/skills). Agents only read, unless you add `--allow-control`. See [AI agents](https://github.com/alisinaee/logspy/blob/main/docs/agents.md). Models can read [`llms.txt`](https://github.com/alisinaee/logspy/blob/main/llms.txt).

## How LOGSPY compares

| Capability | LOGSPY | On-device inspectors (Alice / Chucker) | Talker | Proxy tools (Charles / Proxyman) | Flutter DevTools |
| --- | :---: | :---: | :---: | :---: | :---: |
| Remote browser panel (no USB cable) | ✓ | – | – | – | – |
| On-device viewer | ✓ | ✓ | ✓ | – | – |
| No MITM SSL certificate setup | ✓ | ✓ | ✓ | – | ✓ |
| Multi-device fleet & bug recordings | ✓ | – | – | – | – |
| Error tracking, releases & Sentry DSN drop-in | ✓ | – | – | – | – |
| Console, HTTP, routes & storage in one place | ✓ | HTTP only | Logs / HTTP | HTTP only | Separate tabs |
| AI agent MCP server & CLI | ✓ | – | – | – | – |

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
| [`logspy_core`](https://pub.dev/packages/logspy_core) | [![pub](https://img.shields.io/pub/v/logspy_core?include_prereleases)](https://pub.dev/packages/logspy_core) | Pure-Dart client and secret scrubber, for servers, CLIs and isolates without Flutter. |
| [`logspy_dio`](https://pub.dev/packages/logspy_dio) | [![pub](https://img.shields.io/pub/v/logspy_dio?include_prereleases)](https://pub.dev/packages/logspy_dio) | A read-only Dio interceptor. |
| [`logspy_chopper`](https://pub.dev/packages/logspy_chopper) | [![pub](https://img.shields.io/pub/v/logspy_chopper?include_prereleases)](https://pub.dev/packages/logspy_chopper) | A read-only Chopper interceptor. |
| [`logspy_graphql`](https://pub.dev/packages/logspy_graphql) | [![pub](https://img.shields.io/pub/v/logspy_graphql?include_prereleases)](https://pub.dev/packages/logspy_graphql) | A read-only GraphQL link. Flags GraphQL errors even on HTTP 200. |
| [`logspy_grpc`](https://pub.dev/packages/logspy_grpc) | [![pub](https://img.shields.io/pub/v/logspy_grpc?include_prereleases)](https://pub.dev/packages/logspy_grpc) | A read-only gRPC interceptor for unary and streaming calls. |
| [`logspy_talker`](https://pub.dev/packages/logspy_talker) | [![pub](https://img.shields.io/pub/v/logspy_talker?include_prereleases)](https://pub.dev/packages/logspy_talker) | Sends Talker logs to LOGSPY, keeps your Talker setup as is. |
| [`logspy_logger`](https://pub.dev/packages/logspy_logger) | [![pub](https://img.shields.io/pub/v/logspy_logger?include_prereleases)](https://pub.dev/packages/logspy_logger) | Sends `package:logger` logs to LOGSPY, keeps your own output. |
| [`logspy_logging`](https://pub.dev/packages/logspy_logging) | [![pub](https://img.shields.io/pub/v/logspy_logging?include_prereleases)](https://pub.dev/packages/logspy_logging) | Sends `package:logging` records to LOGSPY. |
| [`logspy_bloc`](https://pub.dev/packages/logspy_bloc) | [![pub](https://img.shields.io/pub/v/logspy_bloc?include_prereleases)](https://pub.dev/packages/logspy_bloc) | A read-only `BlocObserver`: events, transitions, state changes and errors. |
| [`logspy_riverpod`](https://pub.dev/packages/logspy_riverpod) | [![pub](https://img.shields.io/pub/v/logspy_riverpod?include_prereleases)](https://pub.dev/packages/logspy_riverpod) | A read-only Riverpod `ProviderObserver`: adds, updates, disposals and errors. |
| [`logspy_drift`](https://pub.dev/packages/logspy_drift) | [![pub](https://img.shields.io/pub/v/logspy_drift?include_prereleases)](https://pub.dev/packages/logspy_drift) | A read-only Drift interceptor: SQL statements, timing and errors. |
| [`logspy_hive`](https://pub.dev/packages/logspy_hive) | [![pub](https://img.shields.io/pub/v/logspy_hive?include_prereleases)](https://pub.dev/packages/logspy_hive) | Shows Hive boxes in the viewer and the panel, with secrets redacted. |
| [`logspy_mcp`](https://pub.dev/packages/logspy_mcp) | [![pub](https://img.shields.io/pub/v/logspy_mcp?include_prereleases)](https://pub.dev/packages/logspy_mcp) | An MCP server so AI agents can read a running app, and control it if you allow it. |
| [`logspy_cli`](https://pub.dev/packages/logspy_cli) | [![pub](https://img.shields.io/pub/v/logspy_cli?include_prereleases)](https://pub.dev/packages/logspy_cli) | The `logspy` command for terminals, scripts and agents. |

All packages share one version number and are released together.

## MCP server on Glama

[![LOGSPY MCP server on Glama](https://glama.ai/mcp/servers/alisinaee/logspy/badges/score.svg)](https://glama.ai/mcp/servers/alisinaee/logspy)

The [Glama listing](https://glama.ai/mcp/servers/alisinaee/logspy) of [`logspy_mcp`](https://pub.dev/packages/logspy_mcp) shows the server's tools and its quality score.

## Works well with flutter_atlas

LOGSPY shows what your running app does. [flutter_atlas](https://pub.dev/packages/flutter_atlas) maps the code behind it: which screens, state classes and widgets lead to a request, with file and line. Both have an MCP server.

## Your data and security

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/redaction-security.svg" alt="Headers, bodies, URLs, console text and stored values are redacted on the device before they are kept or sent to your own server" width="840">
</p>

- **What leaves the device:** logs, errors, requests with headers and bodies, route names, stored values and device facts. They go only to the server you run. There is no LOGSPY cloud and no analytics.
- **Secrets:** passwords, tokens, cookies, auth headers and card numbers are replaced with `<redacted>` on the device. No rule finds every secret, so [add your own and test them](https://github.com/alisinaee/logspy/blob/main/docs/security.md#redaction).
- **Store builds:** set the flags only in debug, QA and internal builds.
- **Server:** it has no password by default. Set `AUTH_PASSWORD`, keep it on your network or VPN, and use TLS beyond that.

[Security and privacy](https://github.com/alisinaee/logspy/blob/main/docs/security.md) has the full list.

## Repository map

```text
logspy/
├── packages/
│   ├── logspy/          the SDK, with the setup and doctor commands
│   ├── logspy_dio/      Dio interceptor
│   ├── logspy_talker/   Talker bridge
│   ├── logspy_cli/      the logspy command
│   ├── logspy_mcp/      MCP server for agents
│   └── ...              adapters for Bloc, Riverpod, GraphQL and more, and logspy_core
├── server/              the server (Go) and its web panel (React)
├── sdks/                JavaScript, Swift and Android SDKs, versioned on their own
├── protocol/            the wire protocol contract for every SDK
├── example/             a Flutter app for six platforms
├── demo/                the website and the in-browser live demo
├── docs/                guides and diagrams
├── skills/              Agent Skills: logspy-setup, logspy-debug, logspy-cli
└── tool/                version and code generation scripts
```

## Learn more

| | |
| --- | --- |
| [Getting started](https://github.com/alisinaee/logspy/blob/main/docs/getting-started.md) | From nothing to live logs, step by step. |
| [Platforms](https://github.com/alisinaee/logspy/blob/main/docs/platforms.md) | What `setup` changes on each platform, and how to do it by hand. |
| [Admin panel](https://github.com/alisinaee/logspy/blob/main/docs/admin-panel.md) and [Lab](https://github.com/alisinaee/logspy/blob/main/docs/lab.md) | Change what apps capture without a new build, and test it first. |
| [Protocol](https://github.com/alisinaee/logspy/blob/main/docs/protocol.md) | What goes over the wire. |
| [Versioning](https://github.com/alisinaee/logspy/blob/main/docs/versioning.md) | Semantic versioning. No breaking changes before `2.0.0`. |
| [Article: "It crashed on my phone"](https://dev.to/alisinaee/it-crashed-on-my-phone-debugging-a-flutter-app-you-cant-plug-in-2c9) | Debugging a Flutter app you can't plug in, with LOGSPY. |
| [LinkedIn post about LOGSPY](https://www.linkedin.com/posts/alisinaee_flutter-dart-opensource-activity-7544655782588362752-N85c) | A short introduction with pictures, in Persian and English. |

## Questions and ideas

Ask in [Discussions](https://github.com/alisinaee/logspy/discussions), or open an [issue](https://github.com/alisinaee/logspy/issues). New here and want to help? Start with a [good first issue](https://github.com/alisinaee/logspy/issues?q=is%3Aissue+is%3Aopen+label%3A%22good+first+issue%22) and [CONTRIBUTING.md](https://github.com/alisinaee/logspy/blob/main/CONTRIBUTING.md).

If LOGSPY helped you find a bug, a like on [pub.dev](https://pub.dev/packages/logspy) or a star on [GitHub](https://github.com/alisinaee/logspy) helps others find it.

## Author

Created and maintained by **Ali Sinaee** — Senior Flutter Developer & AI-agent engineering (`MCP`, Claude Code, Codex).

<p>
  <a href="https://alisinaee.github.io"><img src="https://img.shields.io/badge/Website-alisinaee.github.io-8B5CF6?style=flat" alt="Website"></a>
  <a href="https://github.com/alisinaee"><img src="https://img.shields.io/badge/GitHub-alisinaee-181717?style=flat&logo=github&logoColor=white" alt="GitHub"></a>
  <a href="https://www.linkedin.com/in/alisinaee/"><img src="https://img.shields.io/badge/LinkedIn-Ali_Sinaee-0A66C2?style=flat" alt="LinkedIn"></a>
</p>

## License

MIT © 2026-present [Ali Sinaee](https://alisinaee.github.io). See [LICENSE](https://github.com/alisinaee/logspy/blob/main/LICENSE).
