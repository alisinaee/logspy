# logspy_dio

<p>
  <a href="https://pub.dev/packages/logspy_dio"><img src="https://img.shields.io/pub/v/logspy_dio?label=pub&color=8B5CF6" alt="pub version"></a>
  <a href="https://pub.dev/packages/logspy_dio/score"><img src="https://img.shields.io/pub/points/logspy_dio" alt="pub points"></a>
  <a href="https://pub.dev/packages/logspy_dio/score"><img src="https://img.shields.io/pub/likes/logspy_dio" alt="pub likes"></a>
  <a href="https://pub.dev/packages/logspy_dio/score"><img src="https://img.shields.io/pub/dm/logspy_dio?color=8B5CF6" alt="pub monthly downloads"></a>
  <a href="https://github.com/alisinaee/logspy/blob/main/LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT license"></a>
</p>

Read-only Dio logger and HTTP network inspector interceptor for [LOGSPY](https://github.com/alisinaee/logspy). Every Dio request shows up live in the LOGSPY web panel and the on-device viewer with headers, bodies, status codes, timing, cURL copy, and HAR export.

<p>
  <b><a href="https://alisinaee.github.io/logspy/">Try the live demo</a></b>
  &nbsp;&middot;&nbsp;
  <b><a href="https://alisinaee.github.io/logspy/docs/">Documentation</a></b>
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/features/network.gif" alt="Live Dio HTTP requests, headers, bodies and cURL export in the LOGSPY web panel" width="680">
</p>

## Install

```sh
flutter pub add logspy logspy_dio
```

## Quick start

```dart
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy_dio/logspy_dio.dart';

void main() {
  final dio = Dio();
  dio.interceptors.add(LogSpyDioInterceptor()); // add it last

  LogSpy.run(() => runApp(const MyApp()));
}

// In MyApp:
// MaterialApp(builder: LogSpy.overlay, ...)
```

Run with LOGSPY enabled (use your machine's LAN IP on a physical device):

```sh
flutter run --dart-define=LOGSPY_ENABLED=true --dart-define=LOGSPY_SERVER=192.168.1.20:6752
```

## How it works & rules

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/integrations-chaining.svg" alt="Dio request claim protocol preventing duplicate dart:io rows and safe startup nesting order" width="760">
</p>

- Add it last, after your other interceptors, so it records the request as it
  leaves your app.
- It only reads. It never changes, resolves or rejects a request or response, unless you set `allowNetworkMock: true`.
- When LOGSPY is off it does nothing.
- It works next to `talker_dio_logger`, retry and auth interceptors. Each retry
  attempt is its own row.
- Sensitive headers such as `Authorization` are redacted by LOGSPY.

## LOGSPY package family

| Package | What it is |
| --- | --- |
| [`logspy_core`](https://pub.dev/packages/logspy_core) | Pure-Dart core client and secret scrubber, with no Flutter dependency. |
| [`logspy`](https://pub.dev/packages/logspy) | Core SDK: console, errors, network, navigation, on-device viewer, and recordings. |
| [`logspy_dio`](https://pub.dev/packages/logspy_dio) | Read-only Dio interceptor (this package). |
| [`logspy_talker`](https://pub.dev/packages/logspy_talker) | Sends Talker logs, errors, and HTTP entries to LOGSPY. |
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

If `logspy_dio` helps you debug faster, consider giving it a **like on [pub.dev](https://pub.dev/packages/logspy_dio)** and a **star on [GitHub](https://github.com/alisinaee/logspy)**.

See the main README for full setup: https://github.com/alisinaee/logspy

## Author & license

Created and maintained by **Ali Sinaee** — [Website](https://alisinaee.github.io) · [GitHub](https://github.com/alisinaee) · [LinkedIn](https://www.linkedin.com/in/alisinaee/)

MIT © 2026-present [Ali Sinaee](https://alisinaee.github.io). See [LICENSE](https://github.com/alisinaee/logspy/blob/main/packages/logspy_dio/LICENSE).
