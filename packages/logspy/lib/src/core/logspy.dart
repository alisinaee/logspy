import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../capture/routes.dart';
import '../model/entries.dart';
import '../recording/last_run.dart';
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
  ///
  /// An error thrown by [body] itself goes to [onError] when given, and the
  /// returned future then completes normally. Without [onError] the future
  /// completes with that error, as when LOGSPY is off.
  static Future<void> run(
    FutureOr<void> Function() body, {
    LogSpyConfig? config,
    void Function(Object error, StackTrace stack)? onError,
  }) async {
    final runtime = LogSpyRuntime.ensure(config ?? LogSpyConfig.fromEnvironment());
    if (runtime == null) {
      if (onError == null) {
        await body();
        return;
      }
      return _runBody(body, onError, (run) => runZonedGuarded(run, onError));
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
    return _runBody(
      body,
      onError,
      (run) => runZoned(run, zoneSpecification: spec),
      record: runtime.recordZoneError,
    );
  }

  // [zone] is an error zone: an error in a future made inside it never
  // reaches a listener outside, so awaiting that future would hang. The
  // outcome of [body] is carried out through a completer of the caller's zone.
  static Future<void> _runBody(
    FutureOr<void> Function() body,
    void Function(Object error, StackTrace stack)? onError,
    void Function(Future<void> Function() run) zone, {
    void Function(Object error, StackTrace stack)? record,
  }) {
    final caller = Zone.current;
    final done = Completer<void>();
    zone(() async {
      try {
        await body();
      } catch (error, stack) {
        record?.call(error, stack);
        caller.run(() {
          if (onError == null) {
            done.completeError(error, stack);
            return;
          }
          try {
            onError(error, stack);
          } catch (handlerError, handlerStack) {
            caller.handleUncaughtError(handlerError, handlerStack);
          }
          done.complete();
        });
        return;
      }
      caller.run(done.complete);
    });
    return done.future;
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

  /// What the previous run left on the device, or null. Needs
  /// `LogSpyConfig.keepLastRun`. It is read from the device just after the app
  /// starts, so it is null until then.
  static LogSpyLastRun? get lastRun => LogSpyRuntime.instance?.lastRun?.lastRun;

  /// Uploads [lastRun] as a recording with a [note], and removes it from the
  /// device. Returns false, and keeps it, when there is nothing to upload, the
  /// note is empty or the upload fails; the reason is in the viewer's System
  /// tab.
  static Future<bool> uploadLastRun({required String note, String? title}) async {
    final runtime = LogSpyRuntime.instance;
    final keeper = runtime?.lastRun;
    if (runtime == null || keeper == null) return false;
    try {
      return await keeper.upload(note: note, title: title) > 0;
    } catch (error) {
      runtime.diagnostics.warn('Could not upload the last run: $error');
      return false;
    }
  }

  /// Removes [lastRun] from the device.
  static Future<void> discardLastRun() async => LogSpyRuntime.instance?.lastRun?.discard();

  /// Stops capturing until [resume], for example on a screen that shows
  /// card numbers.
  static void pause() => LogSpyRuntime.instance?.paused = true;

  /// Starts capturing again after [pause].
  static void resume() => LogSpyRuntime.instance?.paused = false;
}
