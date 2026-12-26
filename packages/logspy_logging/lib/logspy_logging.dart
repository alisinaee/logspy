/// `package:logging` adapter for LOGSPY.
///
/// ```dart
/// final link = LogSpyLogging.attach();
/// ```
library;

import 'dart:async';

import 'package:logging/logging.dart';
import 'package:logspy/integration.dart';

/// Connects a `package:logging` [Logger] to LOGSPY.
abstract final class LogSpyLogging {
  static final Expando<LogSpyLoggingLink> _links = Expando<LogSpyLoggingLink>();

  /// Forwards records from [logger] (defaults to [Logger.root]) to LOGSPY.
  ///
  /// Calling this again on the same [Logger] returns the existing link.
  /// Call `link.detach()` to stop forwarding. Does nothing when LOGSPY is off.
  static LogSpyLoggingLink attach([Logger? logger]) {
    final target = logger ?? Logger.root;
    final existing = _links[target];
    if (existing != null && !existing._detached) return existing;
    final link = LogSpyLoggingLink._(target);
    _links[target] = link;
    return link;
  }
}

/// Active subscription between one [Logger] and LOGSPY.
class LogSpyLoggingLink {
  LogSpyLoggingLink._(this._logger) {
    _subscription = _logger.onRecord.listen(_forward, onError: (Object _, StackTrace __) {});
  }

  final Logger _logger;

  // Cancelled in detach().
  // ignore: cancel_subscriptions
  StreamSubscription<LogRecord>? _subscription;
  bool _detached = false;

  /// Stops forwarding records to LOGSPY. The [Logger] keeps working.
  void detach() {
    _detached = true;
    final sub = _subscription;
    _subscription = null;
    if (sub != null) unawaited(sub.cancel());
  }

  void _forward(LogRecord record) {
    try {
      if (_detached || !LogSpyIntegration.isActive) return;
      final parts = <Object?>[record.message];
      if (record.error != null) parts.add(record.error);
      LogSpyIntegration.log(
        level: _mapLevel(record.level),
        parts: parts,
        tag: record.loggerName.isEmpty ? null : record.loggerName,
        stackTrace: record.stackTrace,
        source: 'logging',
      );
    } catch (_) {
      // Forwarding must never break app logging.
    }
  }

  static LogSpyLevel _mapLevel(Level level) {
    if (level >= Level.SEVERE) return LogSpyLevel.error;
    if (level >= Level.WARNING) return LogSpyLevel.warn;
    if (level >= Level.CONFIG) return LogSpyLevel.info;
    return LogSpyLevel.debug;
  }
}
