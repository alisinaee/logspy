# logspy_drift

Read-only adapter for [LOGSPY](https://github.com/alisinaee/logspy).

## Install

```bash
flutter pub add logspy logspy_drift
```

## Use

```dart
import 'package:drift/drift.dart';
import 'package:logspy_drift/logspy_drift.dart';

QueryExecutor logged(QueryExecutor executor) =>
    executor.interceptWith(LogSpyDriftInterceptor());
```

Pass the result to your database. Queries show as console lines. Arguments are left out unless you set `includeArgs: true`.
