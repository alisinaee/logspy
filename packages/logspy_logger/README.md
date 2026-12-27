# logspy_logger

`package:logger` output adapter for [LOGSPY](https://github.com/alisinaee/logspy). Streams structured log events, errors, and stack traces live to the LOGSPY web panel and on-device viewer.

## Install

```sh
flutter pub add logspy logspy_logger
```

## Quick start

```dart
import 'package:logger/logger.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy_logger/logspy_logger.dart';

final logger = Logger(
  output: LogSpyLogOutput(inner: ConsoleOutput()),
);
```

Run with `--dart-define=LOGSPY_ENABLED=true`. When LOGSPY is off, `LogSpyLogOutput` only forwards to `inner`.
