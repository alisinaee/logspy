@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/recording/recorder.dart';
import 'package:logspy/src/ui/widgets.dart' show plainError;

const LogSpyConfig _config =
    LogSpyConfig(enabled: true, server: 'srv:1', project: 'proj', title: 'My App');

/// The recorder builds `http.Client()` itself, so tests swap the client with
/// `http.runWithClient`.
Future<T> _withClient<T>(Future<T> Function() body, MockClient client) =>
    http.runWithClient(body, () => client);

Object? _unpack(Object? data) {
  if (data is String) {
    return jsonDecode(utf8.decode(zlib.decode(data.codeUnits)));
  }
  return data;
}

/// Pulls the JSON of the `log` file part out of a multipart body.
List<Map<String, Object?>> _items(http.Request request) {
  final body = utf8.decode(request.bodyBytes);
  final match =
      RegExp(r'name="log"; filename="[^"]+"\r\n(?:[^\r\n]+\r\n)*\r\n(.*)\r\n--', dotAll: true)
          .firstMatch(body);
  expect(match, isNotNull, reason: body);
  return (jsonDecode(match!.group(1)!) as List).cast<Map<String, Object?>>();
}

void main() {
  late LogSpyRuntime runtime;
  late LogSpyRecorder recorder;

  setUp(() {
    runtime = LogSpyRuntime.forTest(_config);
    recorder = runtime.recorder;
  });
  tearDown(LogSpyRuntime.reset);

  group('buffer', () {
    test('add counts items and notifies once, later in the same tick', () async {
      var notified = 0;
      recorder.addListener(() => notified++);
      recorder.add('console', {'a': 1});
      recorder.add('network', {'b': 2});
      expect(recorder.length, 2);
      expect(recorder.hasUploadable, isTrue);
      expect(notified, 0);
      await Future<void>.value();
      expect(notified, 1);
    });

    test('system items alone are not uploadable', () {
      recorder.add('system', {'os': 'x'});
      expect(recorder.length, 1);
      expect(recorder.hasUploadable, isFalse);
    });

    test('caps at maxItems, dropping the oldest', () {
      for (var i = 0; i < LogSpyRecorder.maxItems + 10; i++) {
        recorder.add('console', {'n': i});
      }
      expect(recorder.length, LogSpyRecorder.maxItems);
    });

    test('system info outlives everything that is dropped', () {
      recorder.add('system', {'os': 'x'});
      for (var i = 0; i < LogSpyRecorder.maxItems + 10; i++) {
        recorder.add('console', {'n': i});
      }
      expect(recorder.length, LogSpyRecorder.maxItems);
      recorder.start();
      expect(recorder.length, 1, reason: 'a later recording has it too');

      recorder.add('console', {'s': 'x' * 25000000});
      recorder.add('console', {'s': 'x' * 25000000});
      expect(recorder.length, 2);
      expect(recorder.hasUploadable, isTrue);
    });

    test('caps total characters but always keeps the newest item', () {
      final big = 'x' * 25000000;
      recorder.add('console', {'s': big});
      recorder.add('console', {'s': big});
      expect(recorder.length, 1);
    });

    test('clear empties and restarts the clock', () async {
      recorder.add('console', {'a': 1});
      final before = recorder.since;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      recorder.clear();
      expect(recorder.length, 0);
      expect(recorder.since.isAfter(before), isTrue);
    });

    test('data that cannot be encoded is stringified, not lost', () {
      recorder.add('console', {'o': Object()});
      expect(recorder.length, 1);
    });
  });

  group('upload', () {
    test('refuses a blank note and a missing recording', () async {
      recorder.add('console', {'a': 1});
      for (final note in ['', '   ', '\n\t']) {
        await expectLater(recorder.upload(title: 't', note: note), throwsA(isA<ArgumentError>()),
            reason: '"$note"');
      }
      recorder.clear();
      await expectLater(recorder.upload(title: 't', note: 'n'), throwsA(isA<StateError>()));
      recorder.add('system', {'os': 'x'});
      await expectLater(recorder.upload(title: 't', note: 'n'), throwsA(isA<StateError>()));
    });

    test('posts a multipart log file whose last item is meta', () async {
      runtime.currentRoute = '/home';
      recorder.add('console', {
        'id': 'c1',
        'logs': ['hi']
      });
      recorder.add('network', {'id': 'n1', 'url': 'https://x.test'});
      late http.Request seen;
      final count = await _withClient(
        () => recorder.upload(title: 'Crash on login', note: 'Happens after update'),
        MockClient((request) async {
          seen = request;
          return http.Response(jsonEncode({'success': true}), 200);
        }),
      );
      expect(count, 2);
      expect(seen.method, 'POST');
      expect(seen.url.path, '/api/v1/log/upload');
      expect(seen.url.queryParameters['project'], 'proj');
      expect(seen.url.queryParameters['title'], 'My App');
      expect(seen.url.queryParameters['logTitle'], 'Crash on login');
      expect(seen.url.queryParameters['remark'], 'Happens after update');
      expect(seen.url.queryParameters['userAgent'], contains('logspy/'));
      expect(seen.headers['content-type'], startsWith('multipart/form-data'));

      final items = _items(seen);
      expect(items, hasLength(3));
      expect([for (final i in items) i['type']], ['console', 'network', 'meta']);
      expect(_unpack(items[0]['data']), {
        'id': 'c1',
        'logs': ['hi']
      });
      final meta = _unpack(items.last['data'])! as Map<String, Object?>;
      expect(meta['logTitle'], 'Crash on login');
      expect(meta['remark'], 'Happens after update');
      expect(meta['title'], 'My App');
      expect(meta['url'], '/home');
      expect(meta['ua'], contains('logspy/'));
      expect(meta['endTime'] as int, greaterThanOrEqualTo(meta['startTime']! as int));
    });

    test('without a title in the config the app name is sent', () async {
      runtime = LogSpyRuntime.forTest(const LogSpyConfig(server: 'x:1', enabled: true));
      Future<(String?, Object?)> titles() async {
        runtime.recorder.add('console', {'a': 1});
        late http.Request seen;
        await _withClient(
          () => runtime.recorder.upload(title: 't', note: 'n'),
          MockClient((request) async {
            seen = request;
            return http.Response('{}', 200);
          }),
        );
        final meta = _unpack(_items(seen).last['data'])! as Map<String, Object?>;
        return (seen.url.queryParameters['title'], meta['title']);
      }

      expect(await titles(), ('Flutter app', 'Flutter app'));
      runtime.socket.retitle('Shop');
      expect(await titles(), ('Shop', 'Shop'));
    });

    test('a successful upload removes only what was uploaded and keeps system', () async {
      recorder.add('system', {'os': 'x'});
      recorder.add('console', {'a': 1});
      final since = recorder.since;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await _withClient(
        () => recorder.upload(title: 't', note: 'n'),
        MockClient((_) async {
          recorder.add('console', {'late': true});
          return http.Response('{}', 200);
        }),
      );
      expect(recorder.length, 2);
      expect(recorder.hasUploadable, isTrue);
      expect(recorder.since.isAfter(since), isTrue);

      late http.Request seen;
      await _withClient(
        () => recorder.upload(title: 't', note: 'n'),
        MockClient((request) async {
          seen = request;
          return http.Response('{}', 200);
        }),
      );
      final items = _items(seen);
      expect([for (final i in items) i['type']], ['system', 'console', 'meta']);
      expect(_unpack(items[1]['data']), {'late': true});
      expect(recorder.length, 1);
      expect(recorder.hasUploadable, isFalse);
    });

    test('keeps the buffer when the server fails', () async {
      recorder.add('console', {'a': 1});
      await expectLater(
        _withClient(
          () => recorder.upload(title: 't', note: 'n'),
          MockClient((_) async => http.Response('x', 502)),
        ),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('502'))),
      );
      expect(recorder.length, 1);
      expect(recorder.hasUploadable, isTrue);
    });

    test('success false in the body is a failure with the message', () async {
      recorder.add('console', {'a': 1});
      await expectLater(
        _withClient(
          () => recorder.upload(title: 't', note: 'n'),
          MockClient((_) async =>
              http.Response(jsonEncode({'success': false, 'message': 'disk full'}), 200)),
        ),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('disk full'))),
      );
      expect(recorder.length, 1);
    });

    test('a network error propagates and keeps the buffer', () async {
      recorder.add('console', {'a': 1});
      await expectLater(
        _withClient(
          () => recorder.upload(title: 't', note: 'n'),
          MockClient((_) async => throw http.ClientException('offline')),
        ),
        throwsA(isA<http.ClientException>()),
      );
      expect(recorder.length, 1);
    });

    test('a second upload is refused while one runs, whoever asks for it', () async {
      recorder.add('console', {'a': 1});
      final answer = Completer<http.Response>();
      var calls = 0;
      await _withClient(() async {
        final first = recorder.upload(title: 't', note: 'n');
        expect(recorder.isSaving, isTrue);
        final busy = throwsA(isA<StateError>()
            .having((e) => e.message, 'message', 'The recording is already being saved.'));
        await expectLater(recorder.upload(title: 't', note: 'n'), busy);
        await expectLater(recorder.save(note: 'n'), busy);
        answer.complete(http.Response('{}', 200));
        expect(await first, 1);
      }, MockClient((_) {
        calls++;
        return answer.future;
      }));
      expect(calls, 1);
      expect(recorder.isSaving, isFalse);
    });

    test('an answer that stalls fails after 60 seconds and the recording can be sent again', () {
      fakeAsync((async) {
        recorder.add('console', {'a': 1});
        // ignore: close_sinks
        final body = StreamController<List<int>>();
        Object? error;
        http.runWithClient(
          () => recorder.upload(title: 't', note: 'n').then<void>((_) {}, onError: (Object e) {
            error = e;
          }),
          () => MockClient.streaming((_, __) async => http.StreamedResponse(body.stream, 200)),
        );
        async.elapse(const Duration(seconds: 59));
        expect(error, isNull);
        async.elapse(const Duration(seconds: 2));
        expect(plainError(error!), 'The upload did not finish in 60 seconds.');
        expect(recorder.length, 1);

        int? sent;
        http.runWithClient(
          () => recorder.save(note: 'n').then((count) => sent = count),
          () => MockClient((_) async => http.Response('{}', 200)),
        );
        async.flushMicrotasks();
        expect(sent, 1);
      });
    });

    test('save uses a timestamped default title and preserves an explicit one', () async {
      runtime = LogSpyRuntime.forTest(
        const LogSpyConfig(
          enabled: true,
          server: 'srv:1',
          project: 'proj',
          title: 'My App',
          timeZone: LogSpyTimeZone.utc,
        ),
      );
      Future<String?> savedTitle({String? title}) async {
        runtime.recorder.add('console', {'a': 1});
        late http.Request seen;
        await _withClient(
          () => runtime.recorder.save(note: 'check', title: title),
          MockClient((request) async {
            seen = request;
            return http.Response('{}', 200);
          }),
        );
        final meta = _unpack(_items(seen).last['data'])! as Map<String, Object?>;
        expect(seen.url.queryParameters['logTitle'], meta['logTitle']);
        return meta['logTitle'] as String?;
      }

      expect(await savedTitle(), matches(RegExp(r'^Recording \d\d:\d\d$')));
      expect(await savedTitle(title: '   '), matches(RegExp(r'^Recording \d\d:\d\d$')));
      expect(await savedTitle(title: 'Custom title'), 'Custom title');
    });

    test('the injected client is the only one used (no real network)', () async {
      recorder.add('console', {'a': 1});
      var calls = 0;
      await _withClient(
        () => recorder.upload(title: 't', note: 'n'),
        MockClient((_) async {
          calls++;
          return http.Response('{}', 200);
        }),
      );
      expect(calls, 1);
    });
  });
}
