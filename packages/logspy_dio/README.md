# logspy_dio

Dio interceptor for [LOGSPY](https://github.com/alisinaee/logspy). Every Dio
request shows up in the LOGSPY panel and the on-device viewer, with headers,
bodies, status and timing.

## Install

```sh
flutter pub add logspy logspy_dio
```

## Use

```dart
import 'package:logspy_dio/logspy_dio.dart';

dio.interceptors.add(LogSpyDioInterceptor());
```

## How it works & rules

<p align="center">
  <img src="https://raw.githubusercontent.com/alisinaee/logspy/main/docs/assets/integrations-chaining.svg" alt="Dio request claim protocol preventing duplicate dart:io rows and safe startup nesting order" width="760">
</p>

- Add it last, after your other interceptors, so it records the request as it
  leaves your app.
- It only reads. It never changes, resolves or rejects a request or response.
- When LOGSPY is off it does nothing.
- It works next to `talker_dio_logger`, retry and auth interceptors. Each retry
  attempt is its own row.
- Sensitive headers such as `Authorization` are redacted by LOGSPY.

See the main README for setup: https://github.com/alisinaee/logspy

## Author & license

Created and maintained by **Ali Sinaee** — [Website](https://alisinaee.github.io) · [GitHub](https://github.com/alisinaee) · [LinkedIn](https://www.linkedin.com/in/alisinaee/)

MIT © 2026-present [Ali Sinaee](https://alisinaee.github.io). See [LICENSE](https://github.com/alisinaee/logspy/blob/main/packages/logspy_dio/LICENSE).
