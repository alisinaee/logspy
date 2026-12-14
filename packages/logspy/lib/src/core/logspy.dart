import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../capture/routes.dart';
import '../model/entries.dart';
import '../transport/socket.dart';
import '../ui/overlay.dart';
import 'config.dart';
import 'runtime.dart';
import 'version.dart';

/// LOGSPY: remote debugging for Flutter.
///
/// ```dart
/// void main() => LogSpy.run(() => runApp(const MyApp()));
///
/// MaterialApp(
///   builder: LogSpy.overlay,
///   navigatorObservers: [LogSpy.navigatorObserver],
/// );
/// ```
///
/// Turn it on with `--dart-define=LOGSPY_ENABLED=true
/// --dart-define=LOGSPY_SERVER=host:port`. When it is off, every member here
/// does nothing and costs nothing.
abstract final class LogSpy {
  /// The LOGSPY version.
  static const String version = logspyVersion;

  static final ValueNotifier<LogSpyConnection> _off = ValueNotifier(LogSpyConnection.off);

  /// Runs [body], usually `() => runApp(MyApp())`, with LOGSPY.
  ///
  /// Reads the `LOGSPY_*` build flags unless you pass [config]. When LOGSPY is
  /// off this only calls [body].
  ///
  /// Put `LogSpy.run` outermost, outside `SentryFlutter.init` and any
  /// `runZonedGuarded`. LOGSPY never calls `WidgetsFlutterBinding
  /// .ensureInitialized` itself, so it causes no zone mismatch.
  ///
  /// Uncaught errors in the app's zone are recorded, then passed to
  /// [onError] when given (as with `runZonedGuarded`), or else to the parent
  /// zone exactly as without LOGSPY. On native platforms the parent zone
  /// hands them to `PlatformDispatcher.onError`, where Sentry and Crashlytics
  /// see them. Flutter web has no such hook, so on the web pass [onError] to
  /// forward them, for example
  /// `onError: (e, s) => Sentry.captureException(e, stackTrace: s)`.
  static Future<void> run(
    FutureOr<void> Function() body, {
    LogSpyConfig? config,
    void Function(Object error, StackTrace stack)? onError,
  }) async {
    final runtime = LogSpyRuntime.ensure(config ?? LogSpyConfig.fromEnvironment());
    if (runtime == null) {
      if (onError == null) {
        await body();
      } else {
        await runZonedGuarded(() async => body(), onError);
      }
      return;
    }
    final spec = ZoneSpecification.from(
      runtime.console.zoneSpecification,
      handleUncaughtError: (self, parent, zone, error, stack) {
        runtime.recordZoneError(error, stack);
        if (onError != null) {
          try {
            onError(error, stack);
          } catch (handlerError, handlerStack) {
            parent.handleUncaughtError(zone, handlerError, handlerStack);
          }
        } else {
          // Exactly what would have happened without LOGSPY.
          parent.handleUncaughtError(zone, error, stack);
        }
      },
    );
    await runZoned(() async => body(), zoneSpecification: spec);
  }

  /// Starts LOGSPY without running anything, for apps that manage their own
  /// zone. Pass [zoneSpecification] to that zone to capture `print`.
  static void init({LogSpyConfig? config}) {
    LogSpyRuntime.ensure(config ?? LogSpyConfig.fromEnvironment());
  }

  /// A zone specification that captures `print`. Merge it into your own
  /// `runZonedGuarded` call when you use [init] instead of [run]. Null when
  /// LOGSPY is off.
  static ZoneSpecification? get zoneSpecification =>
      LogSpyRuntime.instance?.console.zoneSpecification;

  /// Use as `MaterialApp.builder` (or `WidgetsApp.builder`) to add the
  /// floating button and on-device viewer.
  static Widget overlay(BuildContext context, Widget? child) {
    final runtime = LogSpyRuntime.instance;
    final content = child ?? const SizedBox.shrink();
    if (runtime == null) return content;
    runtime.onBindingReady();
    return LogSpyOverlay(runtime: runtime, child: content);
  }

  /// Wraps an existing `MaterialApp.builder` so LOGSPY's overlay sits on
  /// top of it.
  static LogSpyBuilder wrapBuilder(LogSpyBuilder builder) =>
      (context, child) => overlay(context, builder(context, child));

  static LogSpyNavigatorObserver? _observer;

  /// The navigator observer for your root navigator. One navigator only;
  /// use [createNavigatorObserver] for others.
  static NavigatorObserver get navigatorObserver => _observer ??= LogSpyNavigatorObserver();

  /// A new navigator observer, for nested navigators.
  static NavigatorObserver createNavigatorObserver() => LogSpyNavigatorObserver();

  /// Sends a log line to LOGSPY. [data] can be any value; maps and lists can
  /// be expanded in the panel.
  static void log(
    Object? message, {
    LogSpyLevel level = LogSpyLevel.log,
    Object? data,
    String? tag,
    StackTrace? stackTrace,
  }) {
    LogSpyRuntime.instance?.emitLog(
      level: level,
      parts: [message, if (data != null) data],
      source: LogSpySource.api,
      tag: tag,
      stackTrace: stackTrace?.toString(),
    );
  }

  /// Whether LOGSPY is running.
  static bool get isEnabled => LogSpyRuntime.instance != null;

  /// Connection state, for your own debug menu.
  static ValueListenable<LogSpyConnection> get connection =>
      LogSpyRuntime.instance?.socket.state ?? _off;

  /// Opens the on-device viewer. Needs [overlay] in the widget tree.
  static void openViewer() {
    final requests = LogSpyRuntime.instance?.openViewerRequests;
    if (requests != null) requests.value++;
  }

  /// The panel link for this device, once connected. Handy for bug reports
  /// and Sentry tags.
  static String? get debugLink => LogSpyRuntime.instance?.debugLink;

  /// Stops capturing until [resume], for example on a screen that shows
  /// card numbers.
  static void pause() => LogSpyRuntime.instance?.paused = true;

  /// Starts capturing again after [pause].
  static void resume() => LogSpyRuntime.instance?.paused = false;
}
