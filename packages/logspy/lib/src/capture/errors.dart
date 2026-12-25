import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../core/config.dart';
import '../core/runtime.dart';
import '../format/redact_body.dart';
import '../model/entries.dart';
import '../protocol/atoms.dart';
import '../reports/event.dart';

/// Wraps `FlutterError.onError` and `PlatformDispatcher.onError`. Each
/// wrapper calls the handler that was there before, so Sentry, Crashlytics
/// and the app's own handlers behave exactly as without LOGSPY.
class ErrorHooks {
  ErrorHooks._(this.runtime);

  /// Installs both hooks.
  static ErrorHooks install(LogSpyRuntime runtime) {
    final hooks = ErrorHooks._(runtime);
    hooks._hookFlutter();
    hooks._hookPlatform();
    return hooks;
  }

  /// The owning runtime.
  final LogSpyRuntime runtime;

  // One error can reach LOGSPY more than once: from its zone, then from
  // `PlatformDispatcher.onError`, and there again when [check] has wrapped a
  // handler that calls the one before it (Sentry). Each way brings it once.
  // So an object is new again when one way brings it more often than it was
  // recorded, as with a const exception that is thrown a second time.
  final List<_Sighting> _seen = [];
  static const Object _zone = #zone;

  bool _isNew(Object error, Object way) {
    final now = DateTime.now();
    _seen.removeWhere((s) => now.difference(s.time) > const Duration(seconds: 5));
    var sighting = _seen.where((s) => identical(s.error, error)).firstOrNull;
    if (sighting == null) {
      _seen.add(sighting = _Sighting(error, now));
      if (_seen.length > 64) _seen.removeAt(0);
    }
    sighting.time = now;
    final count = sighting.counts.update(way, (n) => n + 1, ifAbsent: () => 1);
    if (count <= sighting.recorded) return false;
    sighting.recorded = count;
    return true;
  }

  FlutterExceptionHandler? _previousFlutter;
  FlutterExceptionHandler? _ourFlutter;
  ErrorCallback? _previousPlatform;
  ErrorCallback? _ourPlatform;

  void _hookFlutter() {
    _previousFlutter = FlutterError.onError;
    final previous = _previousFlutter;
    final way = Object();
    _ourFlutter = (FlutterErrorDetails details) {
      try {
        if (runtime.capture.errors && _isNew(details, way)) {
          final params = runtime.capture.redactQueryParams;
          runtime.emitLog(
            level: LogSpyLevel.error,
            parts: [redactUrlsInText(_describe(details), params)],
            source: LogSpySource.flutterError,
            tag: details.library,
            stackTrace: details.stack?.toString(),
            errorType: errorTypeOf(details.exception),
          );
        }
      } catch (_) {}
      if (previous != null) {
        runtime.console.whileHandling(details, () => previous(details));
      }
    };
    FlutterError.onError = _ourFlutter;
  }

  // The error, where it was thrown, and in a debug build what else Flutter
  // knows about it: the image, the widget that caused it and its line.
  static String _describe(FlutterErrorDetails details) {
    final lines = [details.exceptionAsString()];
    if (details.context case final context?) lines.add('Thrown ${safeToString(context)}.');
    final collect = details.informationCollector;
    if (kDebugMode && collect != null) {
      try {
        var facts = collect();
        for (final transform in FlutterErrorDetails.propertiesTransformers) {
          facts = transform(facts);
        }
        final renderer =
            TextTreeRenderer(wrapWidthProperties: 100, maxDescendentsTruncatableNode: 5);
        for (final fact in facts) {
          final text = renderer.render(fact).trimRight();
          if (text.isNotEmpty) lines.add(text);
        }
      } catch (_) {}
    }
    return lines.join('\n');
  }

  void _hookPlatform() {
    final dispatcher = PlatformDispatcher.instance;
    _previousPlatform = dispatcher.onError;
    final previous = _previousPlatform;
    final way = Object();
    _ourPlatform = (Object error, StackTrace stack) {
      _recordUncaught(error, stack, way);
      return previous?.call(error, stack) ?? false;
    };
    dispatcher.onError = _ourPlatform;
  }

  /// Records an uncaught error of LOGSPY's zone. It is recorded once, also
  /// when it goes on to `PlatformDispatcher.onError`.
  void recordUncaught(Object error, StackTrace stack) => _recordUncaught(error, stack, _zone);

  void _recordUncaught(Object error, StackTrace stack, Object way) {
    try {
      if (!runtime.capture.errors || !_isNew(error, way)) return;
      final params = runtime.capture.redactQueryParams;
      runtime.emitLog(
        level: LogSpyLevel.error,
        parts: [redactUrlsInText(safeToString(error), params)],
        source: LogSpySource.uncaughtError,
        tag: 'uncaught',
        stackTrace: stack.toString(),
        errorType: errorTypeOf(error),
      );
    } catch (_) {}
  }

  /// Re-wraps any hook another package replaced after LOGSPY started, so
  /// both keep working, and says so in the diagnostics.
  void check() {
    try {
      final errors = runtime.capture.errors;
      if (errors && !identical(FlutterError.onError, _ourFlutter)) {
        runtime.diagnostics.warn(
          'FlutterError.onError was replaced after LOGSPY started (for example by '
          'Sentry or Crashlytics). LOGSPY wrapped the new handler so both still run.',
        );
        _hookFlutter();
      }
      if (errors && !identical(PlatformDispatcher.instance.onError, _ourPlatform)) {
        runtime.diagnostics.warn(
          'PlatformDispatcher.onError was replaced after LOGSPY started. '
          'LOGSPY wrapped the new handler so both still run.',
        );
        _hookPlatform();
      }
      if (!runtime.console.debugPrintHooked) {
        runtime.diagnostics
            .warn('debugPrint was replaced after LOGSPY started; LOGSPY wrapped it again.');
        runtime.console.rehookDebugPrint();
      }
    } catch (_) {}
  }

  /// Whether nobody has replaced or wrapped either handler.
  bool get isTop =>
      identical(FlutterError.onError, _ourFlutter) &&
      identical(PlatformDispatcher.instance.onError, _ourPlatform);

  /// Puts the earlier handlers back where nobody replaced ours.
  void uninstall() {
    if (identical(FlutterError.onError, _ourFlutter)) {
      FlutterError.onError = _previousFlutter;
    }
    if (identical(PlatformDispatcher.instance.onError, _ourPlatform)) {
      PlatformDispatcher.instance.onError = _previousPlatform;
    }
  }
}

/// Whether [message] is the text, or a part of it, that
/// `FlutterError.dumpErrorToConsole` prints for [details].
bool isErrorDump(String message, FlutterErrorDetails details) {
  if (message.startsWith('══╡ EXCEPTION CAUGHT BY ') ||
      message.startsWith('Another exception was thrown: ')) {
    return true;
  }
  // Outside debug builds it is the error, and then the stack.
  if (message.isEmpty) return false;
  if (message == details.exception.toString()) return true;
  final stack = details.stack?.toString() ?? '';
  final firstLine = message.split('\n').first.trim();
  // Whole lines: almost every stack has a short word like `main` somewhere.
  return firstLine.isNotEmpty && stack.split('\n').any((line) => line.trim() == firstLine);
}

class _Sighting {
  _Sighting(this.error, this.time);

  final Object error;
  DateTime time;

  /// How often each way has brought it.
  final Map<Object, int> counts = {};
  int recorded = 0;
}
