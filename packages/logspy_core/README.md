# logspy_core

Pure-Dart core client and secret scrubber for [LOGSPY](https://github.com/alisinaee/logspy) Wire Protocol v1 with zero Flutter dependency. Ideal for `shelf`, `dart_frog`, and CLI tools.

## Install

```bash
dart pub add logspy_core
```

## Use

```dart
import 'package:logspy_core/logspy_core.dart';

final client = LogSpyCoreClient(
  const LogSpyCoreConfig(enabled: true, server: '192.168.1.20:6752'),
);

void main() {
  client.log('Server started', level: LogSpyCoreLevel.info);
  print(client.messages);
}
```

For now it keeps the messages in memory only (`client.messages`). It does not connect to a server yet.
