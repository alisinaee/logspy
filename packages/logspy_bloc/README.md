# logspy_bloc

Read-only `BlocObserver` adapter for [LOGSPY](https://github.com/alisinaee/logspy). Streams Bloc events, transitions, Cubit state changes, and errors live to the LOGSPY web panel and on-device viewer.

## Install

```sh
flutter pub add logspy logspy_bloc
```

## Quick start

```dart
import 'package:bloc/bloc.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy_bloc/logspy_bloc.dart';

void main() {
  Bloc.observer = LogSpyBlocObserver(inner: MyExistingObserver());
  LogSpy.run(() => runApp(const MyApp()));
}
```

Run with `--dart-define=LOGSPY_ENABLED=true`. When LOGSPY is off, `LogSpyBlocObserver` only delegates to `super` and `inner`.
