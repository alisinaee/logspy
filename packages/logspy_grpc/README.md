# logspy_grpc

Read-only adapter for [LOGSPY](https://github.com/alisinaee/logspy).

## Install

```bash
flutter pub add logspy logspy_grpc
```

## Use

```dart
import 'package:logspy_grpc/logspy_grpc.dart';

final client = GreeterClient( // your generated client
  channel,
  interceptors: [LogSpyGrpcInterceptor(host: 'api.example.com')],
);
```
