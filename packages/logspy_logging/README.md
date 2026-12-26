# logspy_logging

Dart `package:logging` adapter for [LOGSPY](https://github.com/alisinaee/logspy). Streams `Logger.root` records, logger names, errors, and stack traces live to the LOGSPY web panel and on-device viewer.

## Install

```sh
flutter pub add logspy logspy_logging
```

## Quick start

```dart
import 'package:logging/logging.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy_logging/logspy_logging.dart';

final link = LogSpyLogging.attach(); // defaults to Logger.root
// link.detach() stops forwarding.
```

Run with `--dart-define=LOGSPY_ENABLED=true`. When LOGSPY is off, `LogSpyLogging` does nothing.
