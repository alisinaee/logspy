# logspy_talker

<p>
  <a href="https://pub.dev/packages/logspy_talker"><img src="https://img.shields.io/pub/v/logspy_talker?label=pub&color=8B5CF6" alt="pub version"></a>
  <a href="https://pub.dev/packages/logspy_talker/score"><img src="https://img.shields.io/pub/points/logspy_talker" alt="pub points"></a>
  <a href="https://pub.dev/packages/logspy_talker/score"><img src="https://img.shields.io/pub/likes/logspy_talker" alt="pub likes"></a>
  <a href="https://pub.dev/packages/logspy_talker/score"><img src="https://img.shields.io/pub/dm/logspy_talker?color=8B5CF6" alt="pub monthly downloads"></a>
  <a href="https://github.com/alisinaee/logspy/blob/main/LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT license"></a>
</p>

Talker logger adapter for [LOGSPY](https://github.com/alisinaee/logspy). Streams Talker logs, errors, exceptions, and events from `talker_dio_logger`, `talker_riverpod_logger`, and `talker_bloc_logger` live to the LOGSPY web panel and the on-device viewer.

<p>
  <b><a href="https://alisinaee.github.io/logspy/">Try the live demo</a></b>
  &nbsp;&middot;&nbsp;
  <b><a href="https://alisinaee.github.io/logspy/docs/">Documentation</a></b>
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/console.gif" alt="Talker logs and errors streamed live to the LOGSPY web panel" width="680">
</p>

## Install

```sh
flutter pub add logspy logspy_talker
```

## Quick start

```dart
import 'package:flutter/material.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy_talker/logspy_talker.dart';
import 'package:talker/talker.dart';

void main() {
  final talker = Talker();
  LogSpyTalker.attach(talker);

  LogSpy.run(() => runApp(const MyApp()));
}

// In MyApp:
// MaterialApp(builder: LogSpy.overlay, ...)
```

Works seamlessly alongside `talker_dio_logger`, `talker_riverpod_logger`, and `talker_bloc_logger` — their events arrive in LOGSPY automatically.

Run with LOGSPY enabled (use your machine's LAN IP on a physical device):

```sh
flutter run --dart-define=LOGSPY_ENABLED=true --dart-define=LOGSPY_SERVER=192.168.1.20:6752
```

## How it works & rules

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/integrations-chaining.svg" alt="Talker stream listener coexistence preserving TalkerObserver while dropping duplicate print echoes" width="760">
</p>

- It listens to `talker.stream`. Your own `TalkerObserver` is never replaced,
  so it keeps working.
- Calling `attach` twice on the same Talker returns the same link.
  `link.detach()` stops forwarding.
- Levels: critical and error become error, warning becomes warn, info becomes
  info, debug and verbose become debug. The Talker title is the tag.
- LOGSPY drops the copy Talker prints to the console, so each line shows once.
- When LOGSPY is off it does nothing.

## LOGSPY package family

| Package | What it is |
| --- | --- |
| [`logspy_core`](https://pub.dev/packages/logspy_core) | Pure-Dart core client and secret scrubber, with no Flutter dependency. |
| [`logspy`](https://pub.dev/packages/logspy) | Core SDK: console, errors, network, navigation, on-device viewer, and recordings. |
| [`logspy_dio`](https://pub.dev/packages/logspy_dio) | Read-only Dio interceptor. |
| [`logspy_talker`](https://pub.dev/packages/logspy_talker) | Sends Talker logs, errors, and HTTP entries to LOGSPY (this package). |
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
| [`logspy_cli`](https://pub.dev/packages/logspy_cli) | The `logspy` command line for terminals, scripts, and agents. |

## Support LOGSPY

If `logspy_talker` helps you debug faster, consider giving it a **like on [pub.dev](https://pub.dev/packages/logspy_talker)** and a **star on [GitHub](https://github.com/alisinaee/logspy)**.

See the main README for full setup: https://github.com/alisinaee/logspy

## Author & license

Created and maintained by **Ali Sinaee** — [Website](https://alisinaee.github.io) · [GitHub](https://github.com/alisinaee) · [LinkedIn](https://www.linkedin.com/in/alisinaee/)

MIT © 2026-present [Ali Sinaee](https://alisinaee.github.io). See [LICENSE](https://github.com/alisinaee/logspy/blob/main/packages/logspy_talker/LICENSE).
