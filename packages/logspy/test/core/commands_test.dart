// fake_async comes with flutter_test but is not a direct dependency.
import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'remote_harness.dart';

/// Runs [body] with a connected device and fake time.
void _remote(String name, void Function(Remote r, FakeAsync async, void Function() flush) body,
    {http.Client? upload, LogSpyConfig config = remoteConfig}) {
  test(name, () {
    fakeAsync((async) {
      void run() {
        final r = Remote(config: config);
        void flush() => async.flushMicrotasks();
        r.connect();
        flush();
        r.join();
        flush();
        body(r, async, flush);
        r.runtime.socket.stop();
        LogSpyRuntime.reset();
        async.flushTimers();
      }

      upload == null ? run() : http.runWithClient(run, () => upload);
    });
  });
}

http.Client _server({int status = 200, List<http.Request>? requests}) =>
    MockClient((request) async {
      requests?.add(request);
      return http.Response('{"success":true}', status);
    });

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(LogSpyRuntime.reset);

  group('replies', () {
    _remote('go to the asking panel only, and are not kept', (r, async, flush) {
      final before = r.runtime.socket.historyLength;
      r.command('/tracking on', from: otherPanel);
      flush();
      expect(r.replies.single.to, otherPanel);
      expect(r.replies.single.type, 'info');
      expect(r.broadcasts, isEmpty);
      expect(r.runtime.socket.historyLength, before);
      expect(r.runtime.store.logs, isEmpty);
    });

    _remote('text without a slash gets the warning', (r, async, flush) {
      r.command('alert(1)');
      r.send('debug', {'not': 'text'});
      flush();
      expect(r.replies.map((l) => l.type), ['warn', 'warn']);
      expect(
        r.replyTexts.first,
        'LOGSPY cannot run code sent from the panel: Dart does not evaluate code at runtime.'
        ' Type /help for what you can do.',
      );
    });

    _remote('the panel clearing its logs gets no answer', (r, async, flush) {
      r.command('console.clear()');
      flush();
      expect(r.unicast, isEmpty);
      expect(r.broadcasts, isEmpty);
    });

    _remote('unknown commands', (r, async, flush) {
      for (final text in [
        '/nope',
        '/',
        '/help me',
        '/tracking',
        '/tracking maybe',
        '/record',
        '/record start now',
        '/run',
        '/HELP',
        '/record save ${'x' * 5000}',
      ]) {
        r.command(text);
      }
      flush();
      expect(r.replyTexts, List.filled(10, 'Unknown command. Type /help.'));
      expect(r.replies.map((l) => l.type).toSet(), {'error'});
    });
  });

  group('help, status and actions', () {
    _remote('/help lists commands and actions', (r, async, flush) {
      r.command('/help');
      flush();
      expect(r.replyTexts.single, contains('/record save <note>'));
      expect(r.replyTexts.single, contains('This app has no actions.'));
      LogSpy.addAction('Add to cart', () => null);
      r.command('/help');
      flush();
      expect(r.replyTexts.last, contains('Actions: Add to cart'));
    });

    _remote('/status tells tracking, recording, user and route', (r, async, flush) {
      r.command('/status');
      flush();
      expect(r.replyTexts.single, 'Tracking: on\nRecording: no\nUser: not set\nRoute: unknown');
      r.runtime.currentRoute = '/cart';
      LogSpy.identify('u1', traits: {'plan': 'pro'});
      LogSpy.startRecording();
      LogSpy.pause();
      r.command('/status');
      flush();
      expect(
        r.replyTexts.last,
        'Tracking: on, but paused by the app\nRecording: yes, for 00:00\n'
        'User: u1 (plan: pro)\nRoute: not captured',
      );
      r.command('/tracking off');
      r.command('/status');
      flush();
      expect(r.replyTexts.last, startsWith('Tracking: off\nRecording: no'));
    });

    _remote('/actions', (r, async, flush) {
      r.command('/actions');
      flush();
      expect(r.replyTexts.single, 'This app has no actions.');
      LogSpy.addAction('A', () => null);
      LogSpy.addAction('B', () => null);
      r.command('/actions');
      flush();
      expect(r.replyTexts.last, 'Actions:\nA\nB');
    });
  });

  group('/run', () {
    _remote('replies done, or the returned value, ignoring case', (r, async, flush) {
      var runs = 0;
      LogSpy.addAction('Add to cart', () {
        runs++;
        return null;
      });
      LogSpy.addAction('Count', () async => 3);
      r.command('/run add TO cart');
      r.command('/run count');
      flush();
      expect(runs, 1);
      expect(r.replyTexts, ['Add to cart: done.', 'Count: 3']);
    });

    _remote('a throwing or failing action gets the error reply', (r, async, flush) {
      LogSpy.addAction('Sync', () => throw StateError('boom'));
      LogSpy.addAction('Async', () async => throw 'later');
      r.command('/run Sync');
      r.command('/run Async');
      flush();
      expect(r.replyTexts, ['Sync failed: Bad state: boom', 'Async failed: later']);
      expect(r.replies.map((l) => l.type), ['error', 'error']);
    });

    _remote('an unknown action', (r, async, flush) {
      r.command('/run rm -rf');
      flush();
      expect(r.replyTexts.single, 'There is no action called rm -rf. Type /actions.');
      expect(r.replies.single.type, 'error');
    });

    _remote('a slow action is reported once', (r, async, flush) {
      final end = Completer<Object?>();
      LogSpy.addAction('Slow', () => end.future);
      r.command('/run Slow');
      flush();
      expect(r.replyTexts, isEmpty);
      // The fake server must answer the heartbeat meanwhile.
      for (var i = 0; i < 6; i++) {
        async.elapse(const Duration(seconds: 5));
        r.channel.serverSend({'type': 'pong'});
        flush();
      }
      expect(r.replyTexts, ['Slow is still running.']);
      end.complete('late');
      flush();
      expect(r.replyTexts, ['Slow is still running.']);
    });

    _remote('removed actions no longer run', (r, async, flush) {
      LogSpy.addAction('Gone', () => null);
      LogSpy.removeAction('gone');
      r.command('/run Gone');
      flush();
      expect(r.replyTexts.single, startsWith('There is no action'));
    });

    test('an action runs in the zone that registered it', () async {
      final r = Remote();
      Object? seen;
      final done = Completer<void>();
      runZoned(
        () => r.runtime.actions.add('Z', () {
          seen = Zone.current[#mark];
          done.complete();
          return null;
        }),
        zoneValues: {#mark: 'app'},
      );
      expect(r.runtime.actions.run('Z', (_, {bool failed = false}) {}), isTrue);
      await done.future;
      expect(seen, 'app');
    });
  });

  group('/tracking', () {
    _remote('stops and starts capture', (r, async, flush) {
      r.command('/tracking off');
      flush();
      LogSpy.log('hidden');
      r.command('/tracking on');
      flush();
      LogSpy.log('shown');
      expect(r.replyTexts, ['Tracking is off.', 'Tracking is on.']);
      expect(r.broadcastTexts, ['shown']);
      expect(r.runtime.store.logs.map((l) => l.text), ['shown']);
    });

    _remote('never undoes the app pause', (r, async, flush) {
      LogSpy.pause();
      r.command('/tracking off');
      r.command('/tracking on');
      r.command('/record start');
      flush();
      LogSpy.log('secret');
      expect(r.replyTexts, [
        'Tracking is off.',
        'Tracking is on, but the app has paused capture on this screen.',
        'Recording started.',
      ]);
      expect(r.runtime.paused, isTrue);
      expect(r.broadcasts, isEmpty);
    });

    List<Object?> answers(Remote r) =>
        [for (final f in r.unicast) (((f['content']! as Map)['data']!) as Map)['type']];

    _remote('storage is not answered while off, system is', (r, async, flush) {
      r.command('/tracking off');
      r.send('refresh', 'AppStorage');
      r.send('refresh', 'system');
      async.elapse(const Duration(seconds: 1));
      expect(answers(r), ['console', 'system']);
    });

    _remote('storage is not answered while the app has paused', (r, async, flush) {
      SharedPreferences.setMockInitialValues({'token': 'SECRET'});
      r.send('refresh', 'AppStorage');
      async.elapse(const Duration(seconds: 1));
      expect(answers(r), ['storage']);

      LogSpy.pause();
      r.send('refresh', 'AppStorage');
      async.elapse(const Duration(seconds: 1));
      expect(answers(r), ['storage']);

      // Asked before the pause, read after it.
      LogSpy.resume();
      r.send('refresh', 'AppStorage');
      LogSpy.pause();
      async.elapse(const Duration(seconds: 1));
      expect(answers(r), ['storage']);

      LogSpy.resume();
      r.send('refresh', 'AppStorage');
      async.elapse(const Duration(seconds: 1));
      expect(answers(r), ['storage', 'storage']);
    });
  });

  group('/record', () {
    final requests = <http.Request>[];

    _remote('start empties the buffer but keeps system info, and turns tracking on',
        (r, async, flush) {
      r.runtime.recorder.add('system', {'a': 1});
      LogSpy.log('old');
      r.command('/tracking off');
      r.command('/record start');
      flush();
      expect(r.replyTexts.last, 'Recording started.');
      expect(LogSpy.tracking.value, isTrue);
      expect(LogSpy.recording.value, isTrue);
      expect(r.runtime.recorder.length, 1);
    });

    _remote('a recording keeps everything, even with the keep switch off', (r, async, flush) {
      unawaited(r.runtime.store.updateSettings(const LogSpySettings(keepLogs: false)));
      flush();
      LogSpy.log('before');
      expect(r.runtime.recorder.length, 0);
      r.command('/record start');
      flush();
      LogSpy.log('during', level: LogSpyLevel.debug);
      expect(r.runtime.recorder.length, 1);
      r.command('/record cancel');
      flush();
      LogSpy.log('after');
      expect(r.runtime.recorder.length, 1);
    });

    _remote('save uploads with the note and ends it', upload: _server(requests: requests),
        (r, async, flush) {
      requests.clear();
      r.command('/record start');
      flush();
      LogSpy.log('one');
      r.command('/record save cart is broken');
      async.elapse(const Duration(seconds: 1));
      expect(r.replyTexts.last, 'Recording saved: 1 items.');
      expect(requests.single.url.queryParameters['remark'], 'cart is broken');
      expect(LogSpy.recording.value, isFalse);
      expect(r.tags.containsKey('recording'), isFalse);
    });

    _remote('a failed upload keeps the recording for a retry', upload: _server(status: 500),
        (r, async, flush) {
      r.command('/record start');
      flush();
      LogSpy.log('one');
      r.command('/record save note');
      async.elapse(const Duration(seconds: 1));
      expect(r.replyTexts.last, 'Could not save the recording: Upload failed: HTTP 500');
      expect(r.replies.last.type, 'error');
      expect(LogSpy.recording.value, isTrue);
      expect(r.runtime.recorder.hasUploadable, isTrue);
      expect(r.runtime.recorder.isSaving, isFalse);
    });

    _remote('save and cancel need a recording, save needs a note', (r, async, flush) {
      r.command('/record save x');
      r.command('/record cancel');
      r.command('/record start');
      r.command('/record save');
      flush();
      expect(r.replyTexts, [
        'No recording is running. Type /record start.',
        'No recording is running. Type /record start.',
        'Recording started.',
        'Add a note: /record save <note>',
      ]);
    });

    _remote('cancel ends it without uploading', (r, async, flush) {
      r.command('/record start');
      flush();
      LogSpy.log('one');
      r.command('/record cancel');
      flush();
      expect(r.replyTexts.last, 'Recording cancelled.');
      expect(LogSpy.recording.value, isFalse);
      expect(r.runtime.recorder.hasUploadable, isTrue);
    });

    _remote('stopping tracking ends the recording and keeps its items', upload: _server(),
        (r, async, flush) {
      LogSpy.startRecording();
      LogSpy.log('kept');
      LogSpy.stopTracking();
      expect(LogSpy.recording.value, isFalse);
      var count = -1;
      unawaited(LogSpy.saveRecording(note: 'n').then((n) => count = n));
      async.elapse(const Duration(seconds: 1));
      expect(count, 1);
    });

    _remote('a recording started during an upload goes on', upload: _server(), (r, async, flush) {
      LogSpy.startRecording();
      LogSpy.log('first');
      unawaited(LogSpy.saveRecording(note: 'n'));
      LogSpy.startRecording();
      final since = r.runtime.recorder.since;
      async.elapse(const Duration(seconds: 1));
      expect(LogSpy.recording.value, isTrue);
      expect(r.runtime.recorder.since, since);
    });

    _remote('a second save while uploading is refused', upload: _server(), (r, async, flush) {
      LogSpy.startRecording();
      LogSpy.log('x');
      unawaited(LogSpy.saveRecording(note: 'n'));
      Object? error;
      unawaited(LogSpy.saveRecording(note: 'n').then((_) {}, onError: (Object e) => error = e));
      async.elapse(const Duration(seconds: 1));
      expect(error, isStateError);
    });
  });

  group('remote control turned off', () {
    final config = remoteConfig.copyWith(remoteControl: false);

    _remote('the panel can read but not change anything', config: config, (r, async, flush) {
      var ran = false;
      LogSpy.addAction('A', () => ran = true);
      for (final command in ['/tracking off', '/record start', '/run A']) {
        r.command(command);
      }
      flush();
      expect(r.replyTexts, everyElement('This app has turned remote control off.'));
      expect(r.replyTexts, hasLength(3));
      expect(ran, isFalse);
      expect(LogSpy.tracking.value, isTrue);
      expect(LogSpy.recording.value, isFalse);
      r.command('/status');
      flush();
      expect(r.replyTexts.last, startsWith('Tracking: on'));
    });

    _remote('the tags offer no controls, but still say who it is', config: config,
        (r, async, flush) {
      LogSpy.identify('u-1');
      LogSpy.addAction('A', () => null);
      LogSpy.startRecording();
      flush();
      expect(r.tags.keys, isNot(anyOf(contains('tracking'), contains('recording'))));
      expect(r.tags.containsKey('actions'), isFalse);
      expect(r.tags['user'], 'u-1');
      expect(LogSpy.recording.value, isTrue, reason: 'the app itself still can');
    });
  });

  group('tags', () {
    _remote('tracking is always there, the rest only when set', (r, async, flush) {
      expect(r.tags, {'tracking': 'on', 'title': 'T', 'name': 'device', 'group': 'proj'});
    });

    _remote('changes in one tick are sent once', (r, async, flush) {
      final before = r.tagsSent.length;
      LogSpy.identify('demo-1042', traits: {'name': 'Sara'});
      LogSpy.addAction('A', () => null);
      LogSpy.startRecording();
      flush();
      expect(r.tagsSent, hasLength(before + 1));
      expect(r.tags['user'], 'demo-1042');
      expect(jsonDecode(r.tags['traits']! as String), {'name': 'Sara'});
      expect(jsonDecode(r.tags['actions']! as String), ['A']);
      expect(int.parse(r.tags['recording']! as String), greaterThan(0));
      expect(r.tags['tracking'], 'on');
    });

    _remote('nothing is sent when the tags end up unchanged', (r, async, flush) {
      final before = r.tagsSent.length;
      LogSpy.stopTracking();
      LogSpy.startTracking();
      LogSpy.identify(null);
      flush();
      expect(r.tagsSent, hasLength(before));
      LogSpy.stopTracking();
      flush();
      expect(r.tags['tracking'], 'off');
    });

    _remote('forgetting the user removes the tags', (r, async, flush) {
      LogSpy.identify('u', traits: {'a': 'b'});
      flush();
      LogSpy.identify('  ', traits: {'a': 'b'});
      flush();
      expect(r.tags.containsKey('user'), isFalse);
      expect(r.tags.containsKey('traits'), isFalse);
    });

    _remote('limits', (r, async, flush) {
      LogSpy.identify('u' * 100, traits: {
        for (var i = 0; i < 12; i++) '$i${'k' * 50}': 'v' * 100,
      });
      for (var i = 0; i < 25; i++) {
        LogSpy.addAction('  $i ${'a' * 50}  ', () => null);
      }
      flush();
      expect((r.tags['user']! as String).length, 80);
      final traits = jsonDecode(r.tags['traits']! as String) as Map;
      expect(traits, hasLength(10));
      expect((traits.keys.first as String).length, 40);
      expect((traits.values.first as String).length, 80);
      final actions = jsonDecode(r.tags['actions']! as String) as List;
      expect(actions, hasLength(20));
      expect((actions.first as String).length, 40);
      expect(r.runtime.actions.names, hasLength(25));
    });

    test('cutting never splits an emoji', () {
      expect(cutText('ab😀', 3), 'ab');
      expect(cutText('abc', 3), 'abc');
    });
  });

  group('LOGSPY off', () {
    test('every member does nothing', () async {
      var ran = false;
      LogSpy.startTracking();
      LogSpy.stopTracking();
      LogSpy.identify('u');
      LogSpy.addAction('a', () => ran = true);
      LogSpy.removeAction('a');
      LogSpy.startRecording();
      LogSpy.cancelRecording();
      expect(await LogSpy.saveRecording(note: ''), 0);
      expect(LogSpy.tracking.value, isFalse);
      expect(LogSpy.recording.value, isFalse);
      expect(ran, isFalse);
    });
  });
}
