# logspy_riverpod

Read-only Riverpod `ProviderObserver` adapter for [LOGSPY](https://github.com/alisinaee/logspy). Streams provider adds, updates, disposals, and errors live to the LOGSPY web panel and on-device viewer.

## Install

```sh
flutter pub add logspy logspy_riverpod
```

## Quick start

```dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy_riverpod/logspy_riverpod.dart';

void main() => LogSpy.run(
      () => runApp(
        const ProviderScope(
          observers: [LogSpyProviderObserver()],
          child: MyApp(),
        ),
      ),
    );
```

Run with `--dart-define=LOGSPY_ENABLED=true`. When LOGSPY is off, `LogSpyProviderObserver` does nothing.
