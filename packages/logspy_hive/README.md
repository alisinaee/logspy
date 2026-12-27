# logspy_hive

Read-only adapter for [LOGSPY](https://github.com/alisinaee/logspy).

## Install

```bash
flutter pub add logspy logspy_hive
```

## Use

```dart
import 'package:hive/hive.dart';
import 'package:logspy/integration.dart';
import 'package:logspy_hive/logspy_hive.dart';

final box = await Hive.openBox<dynamic>('settings');
LogSpyIntegration.registerStorageProvider(LogSpyHiveStorageProvider(box: box));
```

The box shows in the Storage view. It reads up to 200 entries (`maxEntries`).
