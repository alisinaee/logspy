import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../capture/network/mock.dart';
import '../protocol/messages.dart';
import '../rules/body_limit.dart' show utf8Length;
import '../ui/widgets.dart' show plainError;
import 'remote_settings.dart';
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

  // A draft of settings can be longer, in bytes of UTF-8.
  static const int _maxDraft = 32 * 1024;

  static final RegExp _try = RegExp(r'^/settings\s+try\s');

  static final RegExp _tryRest = RegExp(r'^try(\s|$)');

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
      if (_try.hasMatch(text)) {
        if (text.length > _maxDraft || utf8Length(text) > _maxDraft) {
          return _fail(from, 'The draft is over 32 KB.');
        }
      } else if (text.length > _maxLength) {
        return _fail(from, _unknown);
      }
      final match = RegExp(r'^(\S+)\s*([\s\S]*)$').firstMatch(text)!;
      final rest = match[2]!;
      const changes = {'/tracking', '/record', '/run', '/screenshot', '/mock', '/storage'};
      final isSettingsReload = match[1] == '/settings' && rest == 'reload';
      if (!runtime.remoteControl && (changes.contains(match[1]) || isSettingsReload)) {
        return _fail(from, _readOnly);
      }
      switch (match[1]) {
        case '/help' when rest.isEmpty:
          _reply(from, _help());
        case '/status' when rest.isEmpty:
          _reply(from, _status());
        case '/settings' when rest.isEmpty:
          _reply(from, runtime.settingsSummary);
        case '/settings' when rest == 'reload':
          unawaited(_reloadSettings(from));
        case '/settings' when _tryRest.hasMatch(rest):
          _tryDraft(rest.substring(3).trim(), from);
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
        case '/screenshot' when rest.isEmpty:
          unawaited(_screenshot(from));
        case '/perf' when rest.isEmpty:
          _reply(from, runtime.performance.summary());
        case '/mock':
          _mock(rest, from);
        case '/storage':
          unawaited(_storage(rest, from));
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

  void _tryDraft(String draft, Object? from) {
    if (!runtime.mayTry) return _fail(from, _readOnly);
    if (draft == 'off') {
      runtime.stopTrying();
      return _reply(from, 'Back to the published settings.');
    }
    Object? json;
    try {
      json = jsonDecode(draft);
    } catch (_) {}
    if (json is! Map) return _fail(from, 'The draft must be a JSON object: /settings try {…}');
    final settings = LogSpyRemoteSettings.parseDraft(json);
    runtime.tryDraft(settings);
    final left = settings.ignored;
    _reply(
      from,
      'Trying the draft on this device until /settings try off, a restart or '
      '${LogSpyRuntime.tryFor.inMinutes} minutes.'
      '${left.isEmpty ? '' : ' Not valid, left out: ${left.join(', ')}.'}',
    );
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

  Future<void> _reloadSettings(Object? from) async {
    try {
      await runtime.refreshSettings();
      runtime.safely(() => _reply(
            from,
            'Settings reloaded: v${runtime.remoteSettings.version} '
            '(privacy v${runtime.effectivePolicyVersion}).',
          ));
    } catch (error) {
      runtime.safely(() => _fail(from, 'Could not reload settings: ${plainError(error)}'));
    }
  }

  Future<void> _screenshot(Object? from) async {
    if (!runtime.config.allowScreenshot) {
      return _fail(from, 'Screenshots are turned off (set allowScreenshot: true).');
    }
    if (runtime.paused) {
      return _fail(from, 'Capture is paused on this screen.');
    }
    final dataUrl = await runtime.takeScreenshot();
    if (dataUrl == null) {
      return _fail(from, 'Could not capture a screenshot. Ensure LogSpy.overlay is mounted.');
    }
    runtime.safely(() => _reply(from, dataUrl));
  }

  void _mock(String rest, Object? from) {
    if (rest == 'list') {
      final rules = runtime.mocks.rules;
      if (rules.isEmpty) return _reply(from, 'No active mock rules.');
      return _reply(from, rules.map((r) => jsonEncode(r.toJson())).join('\n'));
    }
    if (!runtime.config.allowNetworkMock) {
      return _fail(from, 'Network mocking is turned off (set allowNetworkMock: true).');
    }
    if (rest == 'clear') {
      runtime.mocks.clear();
      return _reply(from, 'Cleared all mock rules.');
    }
    if (rest.startsWith('add ')) {
      try {
        final decoded = jsonDecode(rest.substring(4).trim());
        if (decoded is! Map) return _fail(from, 'Expected JSON object: /mock add {...}');
        final rule = LogSpyMockRule.fromJson(decoded);
        runtime.mocks.add(rule);
        return _reply(from, 'Added mock rule ${rule.id} for "${rule.urlContains}".');
      } catch (e) {
        return _fail(from, 'Invalid mock rule: ${plainError(e)}');
      }
    }
    if (rest.startsWith('remove ')) {
      final id = rest.substring(7).trim();
      final ok = runtime.mocks.remove(id);
      return ok ? _reply(from, 'Removed mock rule $id.') : _fail(from, 'No mock rule "$id".');
    }
    return _fail(from, 'Usage: /mock list | add <json> | remove <id> | clear');
  }

  Future<void> _storage(String rest, Object? from) async {
    if (!runtime.config.allowStorageEdit) {
      return _fail(from, 'Storage editing is turned off (set allowStorageEdit: true).');
    }
    final match = RegExp(r'^(\S+)\s+(\S+)(?:\s+([\s\S]*))?$').firstMatch(rest);
    if (match == null) {
      return _fail(from, 'Usage: /storage set <key> <value> | /storage del <key>');
    }
    final action = match[1]!;
    final key = match[2]!;
    final value = match[3] ?? '';
    if (key.startsWith('logspy.')) {
      return _fail(from, 'Internal logspy.* keys cannot be edited.');
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      if (action == 'set') {
        await prefs.setString(key, value);
        runtime.safely(() => _reply(from, 'Set "$key".'));
      } else if (action == 'del') {
        await prefs.remove(key);
        runtime.safely(() => _reply(from, 'Deleted "$key".'));
      } else {
        runtime.safely(() => _fail(from, 'Usage: /storage set <key> <value> | /storage del <key>'));
      }
    } catch (e) {
      runtime.safely(() => _fail(from, 'Storage update failed: ${plainError(e)}'));
    }
  }

  String _help() {
    final names = runtime.actions.names;
    return [
      'Commands:',
      '/help - this list',
      '/status - tracking, recording, user and route',
      '/settings - active remote settings and overrides',
      '/settings reload - fetch settings from the server',
      '/settings try <json> - try draft settings on this device only',
      '/settings try off - go back to the published settings',
      '/tracking on - start capturing on this device',
      '/tracking off - stop capturing',
      '/record start - start a recording',
      '/record save <note> - upload the recording',
      '/record cancel - end the recording without uploading',
      '/screenshot - capture a PNG screenshot (when allowed)',
      '/perf - show latest FPS, jank, memory and startup marks',
      '/mock list|add <json>|remove <id>|clear - manage opt-in mock rules',
      '/storage set <key> <value> | del <key> - edit SharedPreferences (opt-in)',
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
