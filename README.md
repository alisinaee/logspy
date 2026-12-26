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

A tester's phone shows a red screen. With LOGSPY you see what the app logged, which request failed and with what body, and which screens the tester went through, while it happens. No cable, no `adb logcat`, no "can you send me a screenshot".

## Try it in two minutes

**1. Add the package.** `setup` prepares the platform files. It shows each change and asks first.

```bash
flutter pub add logspy
dart run logspy:setup
```

**2. Add three lines.**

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

**3. Run it with LOGSPY on.**

```bash
flutter run --dart-define=LOGSPY_ENABLED=true
```

Tap the floating **LS** button, then **View logs**. Console, errors, requests and screens are there, and nothing leaves the device.

Without that flag LOGSPY is off: no hooks, no socket, no button. Your store builds stay as they were.

> Does `main` call `WidgetsFlutterBinding.ensureInitialized()`? Move it **inside** `LogSpy.run`, so `print()` lines are captured too.

## Watch it from your browser

Start the server on your computer. No Docker needed:

```bash
dart pub global activate logspy_cli
logspy server run
```

It prints the address of the panel, and the `flutter run` command for a phone on the same network. Run that command, open the panel and pick your device.

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/panel-console.png" alt="The web panel showing a device's console with logs, warnings and errors" width="760">
</p>

Prefer Docker, or want a server for the whole team?

```bash
docker run -d --restart=always -p 6752:6752 --name logspy ghcr.io/alisinaee/logspy-server:latest
```

Something does not connect? `dart run logspy:doctor --server <host:port>` says what to fix. See [Getting started](https://github.com/alisinaee/logspy/blob/main/docs/getting-started.md) and [Troubleshooting](https://github.com/alisinaee/logspy/blob/main/docs/troubleshooting.md).

## What you get

<table>
  <tr>
    <td width="50%" valign="top"><a href="https://github.com/alisinaee/logspy/blob/main/docs/features.md#console"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/console.gif" alt="Live console" width="100%"></a><br><b>Live console</b><br>Logs and errors as they happen. Maps and lists expand.</td>
    <td width="50%" valign="top"><a href="https://github.com/alisinaee/logspy/blob/main/docs/integrations.md"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/network.gif" alt="Every request" width="100%"></a><br><b>Every request</b><br>Dio, <code>http</code> and <code>HttpClient</code>. Headers, bodies, timing. Copy as cURL, export as HAR.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><a href="https://github.com/alisinaee/logspy/blob/main/docs/recordings.md"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/recording.gif" alt="Record a bug" width="100%"></a><br><b>Record a bug</b><br>A tester starts, reproduces it and saves with a note. You replay it later.</td>
    <td width="50%" valign="top"><a href="https://github.com/alisinaee/logspy/blob/main/docs/remote-control.md"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/many-devices.gif" alt="Every device in one list" width="100%"></a><br><b>Every device in one list</b><br>See who uses each device. Switch tracking on only where you need it.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><a href="https://github.com/alisinaee/logspy/blob/main/docs/viewer.md"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/viewer.gif" alt="Viewer on the phone" width="100%"></a><br><b>Viewer on the phone</b><br>The same logs on the device. No laptop and no server needed.</td>
    <td width="50%" valign="top"><a href="https://github.com/alisinaee/logspy/blob/main/docs/agents.md"><img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/ai-agents.gif" alt="AI agents" width="100%"></a><br><b>AI agents</b><br>Claude Code, Codex and Cursor read the live app, find the bug and write the report.</td>
  </tr>
</table>

Also: [screens timeline, storage and system details](https://github.com/alisinaee/logspy/blob/main/docs/features.md), [buttons for testers](https://github.com/alisinaee/logspy/blob/main/docs/remote-control.md#run-actions-in-the-app), [your own colours and texts](https://github.com/alisinaee/logspy/blob/main/docs/customization.md), [errors grouped into issues](https://github.com/alisinaee/logspy/blob/main/docs/reports.md), [settings you change without a new build](https://github.com/alisinaee/logspy/blob/main/docs/admin-panel.md), and [everything from the command line](https://github.com/alisinaee/logspy/blob/main/docs/cli.md).

## Works with what you already use

LOGSPY only watches. It never changes a request, a response or a log line, and every hook calls the handler that was there before.

```dart
dio.interceptors.add(LogSpyDioInterceptor()); // package logspy_dio, add it last
LogSpyTalker.attach(talker);                  // package logspy_talker
final client = LogSpyHttpClient(http.Client());
```

[Integrations](https://github.com/alisinaee/logspy/blob/main/docs/integrations.md) covers Dio, `http`, Talker, Riverpod, Bloc, Sentry, Crashlytics, go_router, auto_route and your own zones.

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

## Your data

- It goes only to the server you run. There is no LOGSPY cloud.
- Passwords, tokens, cookies and auth headers are hidden on the device, before anything is sent. No rule finds every secret, so [add your own and test them](https://github.com/alisinaee/logspy/blob/main/docs/security.md).
- By default the panel has no password. Set `AUTH_PASSWORD` when others can reach it.
- Set the flags only in debug, QA and internal builds.

## Learn more

| | |
| --- | --- |
| [Getting started](https://github.com/alisinaee/logspy/blob/main/docs/getting-started.md) | From nothing to live logs, step by step. |
| [Platforms](https://github.com/alisinaee/logspy/blob/main/docs/platforms.md) | What `setup` changes on each platform, and how to do it by hand. |
| [Configuration](https://github.com/alisinaee/logspy/blob/main/docs/configuration.md) | Every flag, setting and runtime call. |
| [Admin panel](https://github.com/alisinaee/logspy/blob/main/docs/admin-panel.md) and [Lab](https://github.com/alisinaee/logspy/blob/main/docs/lab.md) | Change what apps capture without a new build, and test it first. |
| [AI agents](https://github.com/alisinaee/logspy/blob/main/docs/agents.md) | MCP server and skills. For models: [`llms.txt`](https://github.com/alisinaee/logspy/blob/main/llms.txt). |
| [How LOGSPY stays out of the way](https://github.com/alisinaee/logspy/blob/main/docs/integrations.md#how-logspy-stays-out-of-the-way) | Hooks, order and duplicates. |
| [Protocol](https://github.com/alisinaee/logspy/blob/main/docs/protocol.md) | What goes over the wire. |
| [Versioning](https://github.com/alisinaee/logspy/blob/main/docs/versioning.md) | Semantic versioning. No breaking changes before `2.0.0`. |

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
