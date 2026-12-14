/// Talker adapter for LOGSPY.
///
/// ```dart
/// final talker = Talker();
/// LogSpyTalker.attach(talker);
/// ```
///
/// The adapter listens to `talker.stream`. It never replaces your
/// `TalkerObserver`, so your own observer keeps working.
library;

import 'dart:async';

import 'package:logspy/integration.dart';
import 'package:talker/talker.dart';

/// Connects a [Talker] to LOGSPY.
abstract final class LogSpyTalker {
  static final Expando<LogSpyTalkerLink> _links = Expando<LogSpyTalkerLink>();

  /// Sends everything [talker] logs to LOGSPY.
  ///
  /// Calling it again on the same [talker] returns the existing link. When
  /// LOGSPY is off the link does nothing.
  static LogSpyTalkerLink attach(Talker talker) {
    final existing = _links[talker];
    if (existing != null && !existing._detached) return existing;
    final link = LogSpyTalkerLink._(talker);
    _links[talker] = link;
    return link;
  }
}

/// A live connection between one [Talker] and LOGSPY.
class LogSpyTalkerLink {
  LogSpyTalkerLink._(Talker talker) {
    _subscription = talker.stream.listen(
      _forward,
      onError: (Object _, StackTrace __) {},
    );
  }

  // Cancelled in detach().
  // ignore: cancel_subscriptions
  StreamSubscription<TalkerData>? _subscription;
  bool _detached = false;

  /// Stops sending logs to LOGSPY. The Talker keeps working.
  void detach() {
    _detached = true;
    final sub = _subscription;
    _subscription = null;
    if (sub != null) unawaited(sub.cancel());
  }

  void _forward(TalkerData data) {
    try {
      if (_detached || !LogSpyIntegration.isActive) return;
      final failure = data.exception ?? data.error;
      final level = _level(data, failure != null);
      final parts = <Object?>[];
      final message = data.message;
      if (message != null && message.isNotEmpty) parts.add(message);
      if (failure != null && message != failure.toString()) parts.add(failure);
      if (parts.isEmpty) parts.add(data.title ?? '');
      String? printed;
      try {
        printed = data.generateTextMessage();
      } catch (_) {
        printed = null;
      }
      LogSpyIntegration.log(
        level: level,
        parts: parts,
        tag: data.title,
        stackTrace: failure != null ? data.stackTrace : null,
        printedCopy: printed,
        fromTalker: true,
      );
    } catch (_) {
      // Forwarding must never break the app's logging.
    }
  }

  static LogSpyLevel _level(TalkerData data, bool failed) {
    switch (data.logLevel) {
      case LogLevel.critical:
      case LogLevel.error:
        return LogSpyLevel.error;
      case LogLevel.warning:
        return LogSpyLevel.warn;
      case LogLevel.info:
        return LogSpyLevel.info;
      case LogLevel.debug:
      case LogLevel.verbose:
        return LogSpyLevel.debug;
      case null:
        return failed ? LogSpyLevel.error : LogSpyLevel.log;
    }
  }
}
