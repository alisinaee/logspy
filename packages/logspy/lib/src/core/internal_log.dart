import 'package:flutter/foundation.dart';

/// One message about LOGSPY itself: a failed connection, a dropped message,
/// a hook another package replaced. Shown only in the on-device viewer.
@immutable
class LogSpyDiagnostic {
  /// Creates a diagnostic.
  const LogSpyDiagnostic(this.time, this.message, {this.isWarning = false});

  /// When it happened.
  final DateTime time;

  /// What happened, in plain words.
  final String message;

  /// Warnings need the developer's attention; the rest are informational.
  final bool isWarning;
}

/// LOGSPY's own log. It never prints and never throws, so LOGSPY's problems
/// never show up in the app's console, Sentry or Crashlytics.
class LogSpyDiagnostics extends ChangeNotifier {
  static const int _max = 200;
  final List<LogSpyDiagnostic> _items = [];

  /// Newest last.
  List<LogSpyDiagnostic> get items => List.unmodifiable(_items);

  /// Hides secrets in a message, which can quote an error with a URL in it.
  String Function(String message)? scrub;

  /// Records an informational message.
  void info(String message) => _add(LogSpyDiagnostic(DateTime.now(), message));

  /// Records a warning the developer should act on.
  void warn(String message) => _add(LogSpyDiagnostic(DateTime.now(), message, isWarning: true));

  void _add(LogSpyDiagnostic item) {
    try {
      final safe = scrub?.call(item.message) ?? item.message;
      item = LogSpyDiagnostic(item.time, safe, isWarning: item.isWarning);
      if (_items.isNotEmpty && _items.last.message == item.message) return;
      _items.add(item);
      if (_items.length > _max) _items.removeAt(0);
      notifyListeners();
    } catch (_) {
      // Never let diagnostics fail.
    }
  }
}
