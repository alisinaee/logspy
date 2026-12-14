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

  // An error can reach LOGSPY twice when a handler installed after LOGSPY
  // (Sentry) calls the previous one and [check] wrapped it again. Errors
  // already seen, by identity, are passed on but not recorded again.
  final List<(Object, DateTime)> _seen = [];

  bool _firstSighting(Object item) {
    final now = DateTime.now();
    _seen.removeWhere((e) => now.difference(e.$2) > const Duration(seconds: 5));
    if (_seen.any((e) => identical(e.$1, item))) return false;
    _seen.add((item, now));
    if (_seen.length > 64) _seen.removeAt(0);
    return true;
  }

  FlutterExceptionHandler? _previousFlutter;
  FlutterExceptionHandler? _ourFlutter;
  ErrorCallback? _previousPlatform;
  ErrorCallback? _ourPlatform;

  void _hookFlutter() {
    _previousFlutter = FlutterError.onError;
    final previous = _previousFlutter;
    _ourFlutter = (FlutterErrorDetails details) {
      try {
        if (_firstSighting(details)) {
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
    _ourPlatform = (Object error, StackTrace stack) {
      recordUncaught(error, stack);
      return previous?.call(error, stack) ?? false;
    };
    dispatcher.onError = _ourPlatform;
  }

  /// Records an uncaught error once, whether it arrives through
  /// `PlatformDispatcher.onError`, LOGSPY's zone, or both.
  void recordUncaught(Object error, StackTrace stack) {
    try {
      // Error objects are unique per throw. A thrown constant (a string, a
      // number) is not, so its stack trace is used instead.
      final key = error is String || error is num || error is bool ? stack : error;
      if (!_firstSighting(key)) return;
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
