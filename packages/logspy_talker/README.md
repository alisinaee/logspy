# logspy_talker

Talker adapter for [LOGSPY](https://github.com/alisinaee/logspy). Talker logs,
errors and exceptions show up in the LOGSPY panel and the on-device viewer.

## Install

```sh
flutter pub add logspy logspy_talker
```

## Use

```dart
import 'package:logspy_talker/logspy_talker.dart';

final talker = Talker();
LogSpyTalker.attach(talker);
```

## Rules

- It listens to `talker.stream`. Your own `TalkerObserver` is never replaced,
  so it keeps working.
- Calling `attach` twice on the same Talker returns the same link.
  `link.detach()` stops forwarding.
- Levels: critical and error become error, warning becomes warn, info becomes
  info, debug and verbose become debug. The Talker title is the tag.
- LOGSPY drops the copy Talker prints to the console, so each line shows once.
- When LOGSPY is off it does nothing.

See the main README for setup: https://github.com/alisinaee/logspy
