/// `package:riverpod` observer adapter for LOGSPY.
///
/// ```dart
/// runApp(
///   ProviderScope(
///     observers: const [LogSpyProviderObserver()],
///     child: const MyApp(),
///   ),
/// );
/// ```
library;

import 'package:logspy/integration.dart';
import 'package:riverpod/riverpod.dart';

/// A read-only [ProviderObserver] that forwards Riverpod provider lifecycle
/// events, value updates, and failures to LOGSPY.
///
/// Does nothing when LOGSPY is off.
class LogSpyProviderObserver extends ProviderObserver {
  /// Creates a [LogSpyProviderObserver].
  const LogSpyProviderObserver({
    this.logAdd = true,
    this.logUpdate = true,
    this.logDispose = true,
    this.logError = true,
  });

  /// Log provider initialization in [didAddProvider].
  final bool logAdd;

  /// Log provider value updates in [didUpdateProvider].
  final bool logUpdate;

  /// Log provider disposal in [didDisposeProvider].
  final bool logDispose;

  /// Log provider errors in [providerDidFail].
  final bool logError;

  static String _label(ProviderBase<Object?> provider) =>
      provider.name ?? provider.runtimeType.toString();

  void _emit(
    LogSpyLevel level,
    ProviderBase<Object?> provider,
    List<Object?> parts, {
    StackTrace? stackTrace,
  }) {
    try {
      if (!LogSpyIntegration.isActive) return;
      LogSpyIntegration.log(
        level: level,
        parts: parts,
        tag: 'riverpod:${_label(provider)}',
        stackTrace: stackTrace,
        source: 'riverpod',
      );
    } catch (_) {
      // Forwarding must never break provider execution.
    }
  }

  @override
  void didAddProvider(
    ProviderBase<Object?> provider,
    Object? value,
    ProviderContainer container,
  ) {
    if (logAdd) {
      _emit(LogSpyLevel.debug, provider, ['added', value]);
    }
  }

  @override
  void didUpdateProvider(
    ProviderBase<Object?> provider,
    Object? previousValue,
    Object? newValue,
    ProviderContainer container,
  ) {
    if (logUpdate) {
      _emit(LogSpyLevel.info, provider, [
        'updated',
        {'previous': previousValue, 'value': newValue},
      ]);
    }
  }

  @override
  void didDisposeProvider(
    ProviderBase<Object?> provider,
    ProviderContainer container,
  ) {
    if (logDispose) {
      _emit(LogSpyLevel.debug, provider, ['disposed']);
    }
  }

  @override
  void providerDidFail(
    ProviderBase<Object?> provider,
    Object error,
    StackTrace stackTrace,
    ProviderContainer container,
  ) {
    if (logError) {
      _emit(LogSpyLevel.error, provider, ['failed', error], stackTrace: stackTrace);
    }
  }
}
