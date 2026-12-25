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

## How it works & rules

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/integrations-chaining.svg" alt="Talker stream listener coexistence preserving TalkerObserver while dropping duplicate print echoes" width="760">
</p>

- It listens to `talker.stream`. Your own `TalkerObserver` is never replaced,
  so it keeps working.
- Calling `attach` twice on the same Talker returns the same link.
  `link.detach()` stops forwarding.
- Levels: critical and error become error, warning becomes warn, info becomes
  info, debug and verbose become debug. The Talker title is the tag.
- LOGSPY drops the copy Talker prints to the console, so each line shows once.
- When LOGSPY is off it does nothing.

See the main README for setup: https://github.com/alisinaee/logspy

## Author & license

Created and maintained by **Ali Sinaee** — [Website](https://alisinaee.github.io) · [GitHub](https://github.com/alisinaee) · [LinkedIn](https://www.linkedin.com/in/alisinaee/)

MIT © 2026-present [Ali Sinaee](https://alisinaee.github.io). See [LICENSE](https://github.com/alisinaee/logspy/blob/main/packages/logspy_talker/LICENSE).
