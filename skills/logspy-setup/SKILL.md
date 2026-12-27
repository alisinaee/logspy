---
name: logspy-setup
description: Adds LOGSPY remote debugging to a Flutter app - dependencies, main.dart, platform files, Dio, http, Talker and Sentry wiring - and checks that logs reach the LOGSPY panel. Use when someone asks to add LOGSPY, remote logging, a remote console or network inspector, or a remote debugger to a Flutter app.
---

# Add LOGSPY to a Flutter app

LOGSPY sends a Flutter app's console, errors, network calls and navigation to a
LOGSPY server, where a browser panel shows them live. It is off unless
the build sets `LOGSPY_ENABLED=true`. `LOGSPY_SERVER=host:port` adds the panel;
without it (LOGSPY newer than 1.3.0) the logs stay in the on-device viewer.

Work in the app's folder (the one with `pubspec.yaml` and `lib/main.dart`).

## 1. Look first

Read `pubspec.yaml` and `lib/main.dart`. Note which of these the app uses:

- `dio`, `http`, `talker` / `talker_flutter`, `sentry_flutter`, `firebase_crashlytics`
- a router: `go_router`, `auto_route`, or plain `MaterialApp(routes:)`
- `runZonedGuarded` in `main`
- an existing `MaterialApp.builder`

## 2. Add the packages

```bash
flutter pub add logspy
flutter pub add logspy_dio      # only if the app uses dio
flutter pub add logspy_talker   # only if the app uses talker
# Other adapters, only if the app uses that library:
# logspy_logger, logspy_logging, logspy_bloc, logspy_riverpod,
# logspy_graphql, logspy_grpc, logspy_chopper, logspy_hive, logspy_drift
```

All LOGSPY packages share one version. Keep them on the same one.

## 3. Wrap `main`

`LogSpy.run` goes outermost. Sentry, Crashlytics setup and the app's own work go
inside it.

```dart
import 'package:logspy/logspy.dart';

void main() => LogSpy.run(() async {
      // existing main body, unchanged, for example:
      await SentryFlutter.init((o) => o.dsn = '...', appRunner: () => runApp(const MyApp()));
    });
```

If `main` uses `runZonedGuarded`, keep it and use `init` instead:

```dart
void main() {
  LogSpy.init();
  runZonedGuarded(() => runApp(const MyApp()), onError, zoneSpecification: LogSpy.zoneSpecification);
}
```

Do not add `WidgetsFlutterBinding.ensureInitialized()` for LOGSPY; it does not need it.
If `main` already calls it, move that call inside the `LogSpy.run` body, so
`print()` calls from taps run in LOGSPY's zone and are captured.

If the app runs on the web and uses Sentry, add
`onError: kIsWeb ? (e, s) => Sentry.captureException(e, stackTrace: s) : null`
to `LogSpy.run`: Flutter web has no `PlatformDispatcher.onError`, so Sentry
would otherwise miss uncaught async errors.

## 4. Add the overlay and navigator observer

```dart
MaterialApp(
  builder: LogSpy.overlay,                        // or LogSpy.wrapBuilder(existingBuilder)
  navigatorObservers: [LogSpy.navigatorObserver], // keep existing observers too
)
```

- go_router: `GoRouter(observers: [LogSpy.navigatorObserver], ...)`. Before
  version 17, also `observers: [LogSpy.createNavigatorObserver()]` in each
  `ShellRoute` and `StatefulShellBranch`.
- auto_route: `router.config(navigatorObservers: () => [LogSpy.createNavigatorObserver()])`
- Each extra navigator needs its own `LogSpy.createNavigatorObserver()`.

## 5. Wire the integrations

- Dio: `dio.interceptors.add(LogSpyDioInterceptor());` after all other interceptors.
- http: wrap the client where it is created: `LogSpyHttpClient(http.Client())`.
- Talker: `LogSpyTalker.attach(talker);` once, right after the `Talker` is created. Keep the app's `TalkerObserver`.
- Sentry and Crashlytics: nothing to add; order from step 3 is enough.

Never remove or reorder the app's own interceptors, observers or error handlers.

## 6. Platform files

```bash
dart run logspy:setup --yes
```

It adds the Android `INTERNET` permission, cleartext `http` for debug/profile
builds only, the iOS/macOS local-network keys and the macOS network entitlement.
It changes nothing that is already right.

## 7. Run configuration

Add the flags to the launch config the team uses (for example
`.vscode/launch.json` `toolArgs`, or a `logspy.json` used with
`--dart-define-from-file`). Never add them to release or store builds.

```bash
flutter run --dart-define=LOGSPY_ENABLED=true --dart-define=LOGSPY_SERVER=<lan-ip>:6752
```

On a phone use the computer's LAN address, not `localhost`. The Android emulator
reaches the host at `10.0.2.2`.

## 8. Optional: how it looks, and what testers can do

Only when the user asks:

- The on-device UI in the app's colours or language, other tabs, another button:
  `LogSpyConfig.fromEnvironment(ui: const LogSpyUi(followAppTheme: true))`. See
  docs/customization.md and `example/lib/looks/` for examples to copy.
- A button for testers in the panel, such as "Clear cache":
  `LogSpy.addAction('Clear cache', cache.clear)`. See docs/remote-control.md.

## 9. Check

```bash
dart run logspy:doctor --server <host:port>
flutter analyze
```

Then report: files changed, which integrations were wired, the run command, and
the panel address `http://<host:port>`. Point out that the server's Settings page
(`http://<host:port>/#/settings`, needs `AUTH_PASSWORD` to save) can change what
the app captures, hides and shows without a rebuild, and LOGSPY Lab (`/#/lab`)
tests it. What the app's code limits, the panel cannot open, so add no limits in
code when the user wants to manage them on the server. See docs/admin-panel.md.
If no server runs yet, tell the user to run this in a terminal that stays open
(needs a `logspy_cli` newer than 1.3.0, no Docker). It prints the panel address
and the `flutter run` command:

```bash
dart pub global activate logspy_cli
logspy server run
```

With Docker instead:

```bash
docker run -d -p 6752:6752 --name logspy ghcr.io/alisinaee/logspy-server:latest
```
