import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../capture/network/mock.dart';
import '../capture/routes.dart';
import '../model/entries.dart';
import '../recording/last_run.dart';
import '../reports/reporter.dart';
import '../transport/socket.dart';
import '../ui/customization.dart';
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
/// Turn it on with `--dart-define=LOGSPY_ENABLED=true` and open the viewer
/// with the floating button. Add `--dart-define=LOGSPY_SERVER=host:port` to
/// watch the device in a browser too. When it is off, every member here does
/// nothing and costs nothing.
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

  /// Changes the look of the on-device UI while the app runs. What is open
  /// updates at once. Call it after [run] or [init] has started LOGSPY; when
  /// LOGSPY is off it does nothing.
  static void setUi(LogSpyUi ui) => LogSpyRuntime.instance?.setUi(ui);

  /// The panel link for this device, once connected. Handy for bug reports
  /// and Sentry tags.
  static String? get debugLink => LogSpyRuntime.instance?.debugLink;

  /// What the previous run left on the device, or null. Needs
  /// `LogSpyConfig.keepLastRun`. It is read from the device just after the app
  /// starts, so it is null until then.
  static LogSpyLastRun? get lastRun => LogSpyRuntime.instance?.lastRun?.lastRun;

  /// Uploads [lastRun] as a recording with a required [note], removes it from
  /// the device and returns how many items were uploaded. Returns 0 when there
  /// is nothing to upload or LOGSPY is off.
  ///
  /// Throws a readable error when the upload fails, and then keeps it, so you
  /// can try again.
  static Future<int> uploadLastRun({required String note, String? title}) =>
      LogSpyRuntime.instance?.lastRun?.upload(note: note, title: title) ?? Future.value(0);

  /// Removes [lastRun] from the device.
  static Future<void> discardLastRun() async => LogSpyRuntime.instance?.lastRun?.discard();

  /// Stops capturing until [resume], for example on a screen that shows
  /// card numbers. Nothing the panel or [startTracking] does can undo it.
  static void pause() => LogSpyRuntime.instance?.paused = true;

  /// Starts capturing again after [pause].
  static void resume() => LogSpyRuntime.instance?.paused = false;

  static final ValueNotifier<bool> _never = ValueNotifier(false);

  /// Whether this device is being tracked. Capture happens only while this is
  /// true and the app has not called [pause]. False when LOGSPY is off, and
  /// in [LogSpyTracking.onDemand] until the saved choice has been read.
  static ValueListenable<bool> get tracking => LogSpyRuntime.instance?.tracking ?? _never;

  /// Starts tracking this device, as the panel's `/tracking on` does.
  static void startTracking() => LogSpyRuntime.instance?.setTracking(true);

  /// Stops tracking this device. Nothing is captured, kept or sent until it
  /// starts again. A running recording ends and keeps what it has.
  static void stopTracking() => LogSpyRuntime.instance?.setTracking(false);

  /// Says who is using this device, so testers can find it in the panel.
  /// A null or blank [userId] forgets the user and the traits.
  ///
  /// [userId] is cut to 80 characters. At most 10 [traits] are kept, with
  /// keys cut to 40 characters and values to 80. Both are visible to everyone
  /// who can see the panel's device list.
  static void identify(String? userId, {Map<String, String> traits = const {}}) =>
      LogSpyRuntime.instance?.identify(userId, traits: traits);

  /// Adds an action testers can run from the panel (`/run name`) or from the
  /// on-device sheet. A second action with the same name, ignoring case,
  /// replaces the first.
  ///
  /// The value [run] returns is shown to the tester. Do not return a future
  /// that only ends when a pushed page closes. [name] is trimmed and cut to
  /// 40 characters. The panel lists the first 20 actions.
  static void addAction(String name, FutureOr<Object?> Function() run) =>
      LogSpyRuntime.instance?.actions.add(name, run);

  /// Removes the action called [name].
  static void removeAction(String name) => LogSpyRuntime.instance?.actions.remove(name);

  /// Whether a recording is running.
  static ValueListenable<bool> get recording =>
      LogSpyRuntime.instance?.recorder.recording ?? _never;

  /// Starts a recording: turns tracking on if needed, empties the recording
  /// buffer (system info stays) and starts the clock.
  static void startRecording() => LogSpyRuntime.instance?.startRecording();

  /// Uploads the recording buffer with a required [note], ends the recording
  /// and returns how many items were uploaded. Also uploads what a stopped
  /// recording kept. Returns 0 when LOGSPY is off.
  ///
  /// Throws a readable error when the upload fails. The recording and its
  /// items are then kept, so you can try again.
  static Future<int> saveRecording({required String note, String? title}) =>
      LogSpyRuntime.instance?.recorder.save(note: note, title: title) ?? Future.value(0);

  /// Ends the recording without uploading it.
  static void cancelRecording() => LogSpyRuntime.instance?.recorder.stop();

  /// Captures a downscaled PNG screenshot as a `data:image/png;base64,...` URI
  /// when `LogSpyConfig.allowScreenshot` is true, `LogSpy.overlay` is mounted,
  /// and capture is not paused. Returns null otherwise.
  static Future<String?> takeScreenshot() =>
      LogSpyRuntime.instance?.takeScreenshot() ?? Future.value(null);

  /// Opens the on-device issue screenshot reporter sheet when `LogSpy.overlay`
  /// is mounted.
  static void openIssueReporter({String? title, String? note}) =>
      LogSpyRuntime.instance?.openIssueReporter(title: title, note: note);

  /// Captures a masked screenshot (when allowed) and uploads a manual issue
  /// report directly to the connected LOGSPY server.
  static Future<LogSpyIssueReportResult> reportIssue({
    required String title,
    String? note,
    String severity = 'medium',
    String? screenshotDataUrl,
    String? screenshotCaption,
    bool includeScreenshot = true,
    bool includeBreadcrumbs = true,
  }) =>
      LogSpyRuntime.instance?.reportIssue(
        title: title,
        note: note,
        severity: severity,
        screenshotDataUrl: screenshotDataUrl,
        screenshotCaption: screenshotCaption,
        includeScreenshot: includeScreenshot,
        includeBreadcrumbs: includeBreadcrumbs,
      ) ??
      Future.value(const LogSpyIssueReportResult(ok: false, error: 'LOGSPY is disabled.'));

  /// Signals a shake gesture from the host app's accelerometer listener.
  /// Runs `LogSpyUi.onShake` when set, or opens the viewer when
  /// `LogSpyUi.openOnShake` is true.
  static void triggerShake() => LogSpyRuntime.instance?.triggerShake();

  /// Records a named startup milestone (ms since LOGSPY initialized).
  static int? markStartup(String name) => LogSpyRuntime.instance?.performance.markStartup(name);

  /// Adds an opt-in mock / fault-injection rule (only applied when
  /// `LogSpyConfig.allowNetworkMock` is true).
  static void addMockRule(LogSpyMockRule rule) => LogSpyRuntime.instance?.mocks.add(rule);

  /// Removes a mock rule by [id].
  static void removeMockRule(String id) => LogSpyRuntime.instance?.mocks.remove(id);

  /// Clears all registered mock rules.
  static void clearMockRules() => LogSpyRuntime.instance?.mocks.clear();
}
