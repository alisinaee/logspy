# logspy_chopper

Read-only adapter for [LOGSPY](https://github.com/alisinaee/logspy).

## Install

```bash
flutter pub add logspy
```

## Use

```dart
import 'package:chopper/chopper.dart';
import 'package:logspy/logspy.dart';

final chopper = ChopperClient(
  baseUrl: Uri.parse('https://api.example.com'),
  client: LogSpyHttpClient(),
);
```

In logspy_chopper 1.5.0 the interceptor lists each request twice on phones and desktop, so use `LogSpyHttpClient` until the next version.
