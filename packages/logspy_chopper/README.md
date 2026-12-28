# logspy_chopper

Read-only adapter for [LOGSPY](https://github.com/alisinaee/logspy).

## Install

```bash
flutter pub add logspy           # for LogSpyHttpClient
flutter pub add logspy_chopper   # for LogSpyChopperInterceptor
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

From logspy_chopper 1.5.1 you can use `LogSpyChopperInterceptor` instead:

```dart
import 'package:logspy_chopper/logspy_chopper.dart';

final chopper = ChopperClient(
  interceptors: [const LogSpyChopperInterceptor()],
);
```

Do not use both together. In 1.5.0 the interceptor lists each request twice on phones and desktop.
