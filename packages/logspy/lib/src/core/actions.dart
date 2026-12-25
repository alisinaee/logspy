import 'dart:async';

import '../format/text.dart';
import '../protocol/atoms.dart';
import '../ui/strings.dart';
import 'runtime.dart';

/// The actions the app registered, and running them safely.
class LogSpyActions {
  /// Creates the registry for [runtime].
  LogSpyActions(this.runtime);

  /// Most action names sent in the room tags.
  static const int maxListed = 20;

  /// Longest action name.
  static const int maxName = 40;

  /// How long an action may run before the tester is told it still is.
  static const Duration slow = Duration(seconds: 30);

  /// The owning runtime.
  final LogSpyRuntime runtime;

  // Keyed by lower-case name, in the order first added.
  final Map<String, _Action> _actions = {};

  static String _clean(String name) => cutText(name.trim(), maxName).trim();

  /// The names, in the order first added.
  List<String> get names => [for (final a in _actions.values) a.name];

  /// The registered spelling of [name], or null. Ignores case.
  String? find(String name) => _actions[_clean(name).toLowerCase()]?.name;

  /// Adds or replaces the action called [name]. A blank name is ignored.
  void add(String name, FutureOr<Object?> Function() run) {
    runtime.safely(() {
      final clean = _clean(name);
      if (clean.isEmpty) return;
      _actions[clean.toLowerCase()] = _Action(clean, run, Zone.current);
      runtime.changed();
    });
  }

  /// Removes the action called [name].
  void remove(String name) {
    runtime.safely(() {
      if (_actions.remove(_clean(name).toLowerCase()) != null) runtime.changed();
    });
  }

  /// Runs the action called [name] and calls [report] once with the outcome.
  /// Returns false when there is no such action. Never throws. [strings] words
  /// the outcome; the panel gets English.
  bool run(
    String name,
    void Function(String text, {bool failed}) report, {
    LogSpyStrings strings = const LogSpyStrings(),
  }) {
    final action = _actions[_clean(name).toLowerCase()];
    if (action == null) return false;
    // In the zone that registered it, so its prints and stray errors are the
    // app's. Nothing outside awaits it: a failed future never crosses zones.
    runtime.safely(() => action.zone.run(() => unawaited(_run(action, report, strings))));
    return true;
  }

  Future<void> _run(
    _Action action,
    void Function(String text, {bool failed}) report,
    LogSpyStrings strings,
  ) async {
    var reported = false;
    void done(String text, {bool failed = false}) {
      if (reported) return;
      reported = true;
      runtime.safely(() => report(text, failed: failed));
    }

    String word(String template, [String value = '']) => template
        .replaceFirst('{name}', action.name)
        .replaceFirst('{result}', value)
        .replaceFirst('{error}', value);
    final timer = Timer(slow, () => done(word(strings.actionRunning)));
    try {
      final result = await Future<Object?>.sync(action.run);
      done(result == null ? word(strings.actionDone) : word(strings.actionResult, _short(result)));
    } catch (error) {
      done(word(strings.actionFailed, _short(error)), failed: true);
    } finally {
      timer.cancel();
    }
  }

  static String _short(Object value) {
    final text = safeToString(value);
    return text.length > 2000 ? '${cutText(text, 2000)}…' : text;
  }
}

class _Action {
  _Action(this.name, this.run, this.zone);
  final String name;
  final FutureOr<Object?> Function() run;
  final Zone zone;
}
