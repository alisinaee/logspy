/// `package:logger` output adapter for LOGSPY.
///
/// ```dart
/// final logger = Logger(
///   output: LogSpyLogOutput(inner: ConsoleOutput()),
/// );
/// ```
library;

import 'package:logger/logger.dart';
import 'package:logspy/integration.dart';

/// A read-only [LogOutput] that forwards structured log events to LOGSPY.
///
/// Optionally forwards formatted lines to [inner] so normal console output
/// keeps working. Does nothing when LOGSPY is off.
class LogSpyLogOutput extends LogOutput {
  /// Creates a [LogSpyLogOutput].
  ///
  /// Pass [inner] to keep printing lines to another [LogOutput], or combine
  /// with `MultiOutput([ConsoleOutput(), LogSpyLogOutput()])`.
  LogSpyLogOutput({this.inner});

  /// Optional downstream output that still receives every [OutputEvent].
  final LogOutput? inner;

  @override
  Future<void> init() async {
    await inner?.init();
  }

  @override
  void output(OutputEvent event) {
    try {
      if (LogSpyIntegration.isActive) {
        final origin = event.origin;
        final parts = <Object?>[origin.message];
        final error = origin.error;
        if (error != null && origin.message != error) parts.add(error);
        LogSpyIntegration.log(
          level: _mapLevel(event.level),
          parts: parts,
          stackTrace: origin.stackTrace,
          printedCopy: event.lines.isEmpty ? null : event.lines.join('\n'),
          source: 'logger',
        );
      }
    } catch (_) {
      // Forwarding must never break app logging.
    }
    inner?.output(event);
  }

  @override
  Future<void> destroy() async {
    await inner?.destroy();
  }

  static LogSpyLevel _mapLevel(Level level) {
    switch (level) {
      case Level.trace:
      case Level.debug:
      case Level.all:
        return LogSpyLevel.debug;
      case Level.info:
        return LogSpyLevel.info;
      case Level.warning:
        return LogSpyLevel.warn;
      case Level.error:
      case Level.fatal:
        return LogSpyLevel.error;
      case Level.off:
      // ignore: deprecated_member_use
      case Level.verbose:
      // ignore: deprecated_member_use
      case Level.wtf:
      // ignore: deprecated_member_use
      case Level.nothing:
        return LogSpyLevel.log;
    }
  }
}
