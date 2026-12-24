import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../core/config.dart';
import '../core/runtime.dart';
import '../model/entries.dart';
import '../protocol/atoms.dart';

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
        if (_isNew(details, way)) {
          runtime.emitLog(
            level: LogSpyLevel.error,
            parts: [
              details.exceptionAsString(),
              if (details.context != null) safeToString(details.context),
            ],
            source: LogSpySource.flutterError,
            tag: details.library,
            stackTrace: details.stack?.toString(),
          );
        }
      } catch (_) {}
      if (previous != null) previous(details);
    };
    FlutterError.onError = _ourFlutter;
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
      if (!_isNew(error, way)) return;
      runtime.emitLog(
        level: LogSpyLevel.error,
        parts: [safeToString(error)],
        source: LogSpySource.uncaughtError,
        tag: 'uncaught',
        stackTrace: stack.toString(),
      );
    } catch (_) {}
  }

  /// Re-wraps any hook another package replaced after LOGSPY started, so
  /// both keep working, and says so in the diagnostics.
  void check() {
    try {
      if (!identical(FlutterError.onError, _ourFlutter)) {
        runtime.diagnostics.warn(
          'FlutterError.onError was replaced after LOGSPY started (for example by '
          'Sentry or Crashlytics). LOGSPY wrapped the new handler so both still run.',
        );
        _hookFlutter();
      }
      if (!identical(PlatformDispatcher.instance.onError, _ourPlatform)) {
        runtime.diagnostics.warn(
          'PlatformDispatcher.onError was replaced after LOGSPY started. '
          'LOGSPY wrapped the new handler so both still run.',
        );
        _hookPlatform();
      }
      if (runtime.config.capture.debugPrint && !runtime.console.debugPrintHooked) {
        runtime.diagnostics
            .warn('debugPrint was replaced after LOGSPY started; LOGSPY wrapped it again.');
        runtime.console.rehookDebugPrint();
      }
    } catch (_) {}
  }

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

class _Sighting {
  _Sighting(this.error, this.time);

  final Object error;
  DateTime time;

  /// How often each way has brought it.
  final Map<Object, int> counts = {};
  int recorded = 0;
}
