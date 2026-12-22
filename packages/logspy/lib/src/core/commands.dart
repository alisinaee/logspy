import 'dart:async';

import '../protocol/messages.dart';
import '../ui/widgets.dart' show plainError;
import 'runtime.dart';

/// The slash commands a panel sends as `debug` requests. Only the commands
/// listed here and the app's registered actions do anything.
class LogSpyCommands {
  /// Creates the command handler for [runtime].
  LogSpyCommands(this.runtime);

  /// The owning runtime.
  final LogSpyRuntime runtime;

  // Longer input is not a command.
  static const int _maxLength = 4000;

  static const String _noCode =
      'LOGSPY cannot run code sent from the panel: Dart does not evaluate code at runtime.'
      ' Type /help for what you can do.';

  static const String _unknown = 'Unknown command. Type /help.';

  static const String _readOnly = 'This app has turned remote control off.';

  static const String _pausedReply =
      'Tracking is on, but the app has paused capture on this screen.';

  /// Handles the text of one `debug` request from the panel [from].
  void handle(Object? data, Object? from) {
    runtime.safely(() {
      final text = data is String ? data.trim() : '';
      // The panel's "clear logs". An answer would leave a line behind.
      if (text == 'console.clear()') return;
      if (!text.startsWith('/')) return _reply(from, _noCode, type: 'warn');
      if (text.length > _maxLength) return _fail(from, _unknown);
      final match = RegExp(r'^(\S+)\s*([\s\S]*)$').firstMatch(text)!;
      final rest = match[2]!;
      const changes = {'/tracking', '/record', '/run'};
      if (!runtime.config.remoteControl && changes.contains(match[1])) {
        return _fail(from, _readOnly);
      }
      switch (match[1]) {
        case '/help' when rest.isEmpty:
          _reply(from, _help());
        case '/status' when rest.isEmpty:
          _reply(from, _status());
        case '/tracking' when rest == 'on':
          runtime.setTracking(true);
          _reply(from, runtime.paused ? _pausedReply : 'Tracking is on.');
        case '/tracking' when rest == 'off':
          runtime.setTracking(false);
          _reply(from, 'Tracking is off.');
        case '/record':
          _record(rest, from);
        case '/actions' when rest.isEmpty:
          _reply(from, _actionList());
        case '/run' when rest.isNotEmpty:
          final found = runtime.actions.run(
            rest,
            (text, {bool failed = false}) => _reply(from, text, type: failed ? 'error' : 'info'),
          );
          if (!found) _fail(from, 'There is no action called $rest. Type /actions.');
        default:
          _fail(from, _unknown);
      }
    });
  }

  void _record(String rest, Object? from) {
    final match = RegExp(r'^(\S*)\s*([\s\S]*)$').firstMatch(rest)!;
    final note = match[2]!;
    final recorder = runtime.recorder;
    const none = 'No recording is running. Type /record start.';
    switch (match[1]) {
      case 'start' when note.isEmpty:
        runtime.startRecording();
        _reply(from, 'Recording started.');
      case 'save':
        if (recorder.startedAt == null) return _fail(from, none);
        if (note.isEmpty) return _fail(from, 'Add a note: /record save <note>');
        unawaited(_save(note, from));
      case 'cancel' when note.isEmpty:
        if (recorder.startedAt == null) return _fail(from, none);
        recorder.stop();
        _reply(from, 'Recording cancelled.');
      default:
        _fail(from, _unknown);
    }
  }

  Future<void> _save(String note, Object? from) async {
    try {
      final count = await runtime.recorder.save(note: note);
      runtime.safely(() => _reply(from, 'Recording saved: $count items.'));
    } catch (error) {
      runtime.safely(() => _fail(from, 'Could not save the recording: ${plainError(error)}'));
    }
  }

  String _help() {
    final names = runtime.actions.names;
    return [
      'Commands:',
      '/help - this list',
      '/status - tracking, recording, user and route',
      '/tracking on - start capturing on this device',
      '/tracking off - stop capturing',
      '/record start - start a recording',
      '/record save <note> - upload the recording',
      '/record cancel - end the recording without uploading',
      '/actions - list the app\'s actions',
      '/run <action name> - run an action',
      names.isEmpty ? 'This app has no actions.' : 'Actions: ${names.join(', ')}',
    ].join('\n');
  }

  String _status() {
    final started = runtime.recorder.startedAt;
    final on = runtime.tracking.value;
    final route = runtime.currentRoute;
    final traits = runtime.traits.entries.map((e) => '${e.key}: ${e.value}').join(', ');
    return [
      'Tracking: ${!on ? 'off' : runtime.paused ? 'on, but paused by the app' : 'on'}',
      'Recording: ${started == null ? 'no' : 'yes, for ${_elapsed(started)}'}',
      'User: ${runtime.userId ?? 'not set'}${traits.isEmpty ? '' : ' ($traits)'}',
      'Route: ${!runtime.accepting ? 'not captured' : route.isEmpty ? 'unknown' : route}',
    ].join('\n');
  }

  static String _elapsed(DateTime since) {
    final seconds = DateTime.now().difference(since).inSeconds;
    final two = (seconds % 60).toString().padLeft(2, '0');
    return '${(seconds ~/ 60).toString().padLeft(2, '0')}:$two';
  }

  String _actionList() {
    final names = runtime.actions.names;
    if (names.isEmpty) return 'This app has no actions.';
    return ['Actions:', for (final name in names) name].join('\n');
  }

  void _fail(Object? from, String text) => _reply(from, text, type: 'error');

  // To the asking panel only, and not kept for other panels.
  void _reply(Object? from, String text, {String type = 'info'}) {
    runtime.socket.reply(
      makeMessage('console', {
        'logType': type,
        'logs': [runtime.atoms.encode(text)],
        'time': DateTime.now().millisecondsSinceEpoch,
        'url': runtime.accepting ? runtime.currentRoute : '',
      }),
      from,
    );
  }
}
