# logspy_chopper

Read-only adapter for [LOGSPY](https://github.com/alisinaee/logspy).

## Install

```bash
flutter pub add logspy logspy_chopper
```

## Use

```dart
import 'package:chopper/chopper.dart';
import 'package:logspy_chopper/logspy_chopper.dart';

final chopper = ChopperClient(
  baseUrl: Uri.parse('https://api.example.com'),
  interceptors: [const LogSpyChopperInterceptor()],
);
```
