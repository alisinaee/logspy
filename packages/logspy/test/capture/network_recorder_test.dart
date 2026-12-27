import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/integration.dart' show LogSpyIntegration;
import 'package:logspy/src/capture/network/form_body.dart';
import 'package:logspy/src/capture/network/recorder.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';

LogSpyConfig _config({LogSpyCapture capture = const LogSpyCapture()}) =>
    LogSpyConfig(enabled: true, server: 'srv:6752', capture: capture);

void main() {
  late LogSpyRuntime runtime;
  late NetworkRecorder network;
  final url = Uri.parse('https://api.test/items?x=1');

  setUp(() {
    runtime = LogSpyRuntime.forTest(_config());
    network = runtime.network;
  });
  tearDown(LogSpyRuntime.reset);

  group('wants', () {
    test('accepts ordinary urls', () => expect(network.wants(url), isTrue));

    test('refuses everything when network capture is off', () {
      final r = LogSpyRuntime.forTest(_config(capture: const LogSpyCapture(network: false)));
      expect(r.network.wants(url), isFalse);
      expect(r.network.start(method: 'GET', url: url, source: 'io'), isNull);
    });

    test('refuses while paused', () {
      runtime.paused = true;
      expect(network.wants(url), isFalse);
      runtime.paused = false;
      expect(network.wants(url), isTrue);
    });

    test('skips its own server traffic', () {
      expect(network.wants(Uri.parse('http://srv:6752/api/v1/room/create')), isFalse);
      expect(network.wants(Uri.parse('ws://srv:6752/api/v1/ws/room/join')), isFalse);
      expect(network.wants(Uri.parse('http://srv:9999/other')), isTrue);
    });

    test('ignoreUrls matches by substring', () {
      final r = LogSpyRuntime.forTest(
          _config(capture: const LogSpyCapture(ignoreUrls: ['analytics', '/health'])));
      expect(r.network.wants(Uri.parse('https://a.test/analytics/event')), isFalse);
      expect(r.network.wants(Uri.parse('https://a.test/health')), isFalse);
      expect(r.network.wants(Uri.parse('https://a.test/users')), isTrue);
    });
  });

  group('claims', () {
    test('a claim is consumed once', () {
      network.claim('get', url);
      expect(network.takeClaim('GET', url), isTrue);
      expect(network.takeClaim('GET', url), isFalse);
    });

    test('two claims serve two requests', () {
      network.claim('GET', url);
      network.claim('GET', url);
      expect(network.takeClaim('GET', url), isTrue);
      expect(network.takeClaim('GET', url), isTrue);
      expect(network.takeClaim('GET', url), isFalse);
    });

    test('method and url must match; fragments are ignored', () {
      network.claim('GET', url);
      expect(network.takeClaim('POST', url), isFalse);
      expect(network.takeClaim('GET', Uri.parse('https://api.test/items?x=2')), isFalse);
      expect(network.takeClaim('GET', url.replace(fragment: 'top')), isTrue);
    });

    test('nothing to take by default', () => expect(network.takeClaim('GET', url), isFalse));

    test('start with claimIo claims the request', () {
      network.start(method: 'get', url: url, source: 'http', claimIo: true);
      expect(network.takeClaim('GET', url), isTrue);
    });

    test('start without claimIo does not claim', () {
      network.start(method: 'GET', url: url, source: 'io');
      expect(network.takeClaim('GET', url), isFalse);
    });

    test('LogSpyIntegration.claimDuring claims only while sending', () async {
      addTearDown(LogSpyRuntime.reset);
      expect(LogSpyIntegration.claimDuring('POST', url, () => 1), 1);
      final active = LogSpyRuntime.forTest(_config(), activate: true);

      final taken = await LogSpyIntegration.claimDuring('post', url, () async {
        await null;
        return [active.network.takeClaim('POST', url), active.network.takeClaim('POST', url)];
      });
      LogSpyIntegration.claimDuring('POST', url, () {});

      expect(taken, [true, false]);
      expect(active.network.takeClaim('POST', url), isFalse);
      expect(active.network.claimCount, 0);
    });

    test('a refused start does not claim', () {
      runtime.paused = true;
      expect(network.start(method: 'GET', url: url, source: 'http', claimIo: true), isNull);
      runtime.paused = false;
      expect(network.takeClaim('GET', url), isFalse);
    });
  });

  group('start', () {
    test('creates and emits an open entry', () {
      final call = network.start(
        method: 'post',
        url: url,
        source: 'dio',
        headers: const [MapEntry('Accept', 'a/b')],
        body: '{"a":1}',
      )!;
      final e = call.entry;
      expect(e.method, 'POST');
      expect(e.url, url);
      expect(e.source, 'dio');
      expect(e.readyState, 1);
      expect(e.requestBody, '{"a":1}');
      expect(runtime.store.requests, [e]);
      expect(e.revision, 1);
      expect(runtime.socket.historyLength, 1);
    });

    test('redacts secret headers in any case, keeps others', () {
      final call = network.start(
        method: 'GET',
        url: url,
        source: 'io',
        headers: const [
          MapEntry('Authorization', 'Bearer secret'),
          MapEntry('COOKIE', 'sid=1'),
          MapEntry('x-api-key', 'k'),
          MapEntry('Accept', 'text/plain'),
        ],
      )!;
      final values = {for (final h in call.entry.requestHeaders) h.key: h.value};
      expect(values['Authorization'], '<redacted>');
      expect(values['COOKIE'], '<redacted>');
      expect(values['x-api-key'], '<redacted>');
      expect(values['Accept'], 'text/plain');
      expect(jsonEncode(call.entry.toWire()), isNot(contains('secret')));
    });

    test('redactHeaders from the config are honoured', () {
      final r =
          LogSpyRuntime.forTest(_config(capture: const LogSpyCapture(redactHeaders: {'x-custom'})));
      final call = r.network.start(
        method: 'GET',
        url: url,
        source: 'io',
        headers: const [
          MapEntry('X-Custom', 'v'),
          MapEntry('X-Api-Key', 'visible'),
          MapEntry('Authorization', 'still-secret-by-body-key'),
        ],
      )!;
      final values = {for (final h in call.entry.requestHeaders) h.key: h.value};
      expect(values['X-Custom'], '<redacted>');
      expect(values['X-Api-Key'], 'visible');
      expect(values['Authorization'], '<redacted>');
    });

    test('byte bodies use the request content type', () {
      final call = network.start(
        method: 'POST',
        url: url,
        source: 'io',
        headers: const [MapEntry('Content-Type', 'application/json')],
        body: utf8.encode('{"k":"v"}'),
      )!;
      expect(call.entry.requestBody, '{"k":"v"}');
    });
  });

  group('a form', () {
    const form = LogSpyFormBody(
      fields: [MapEntry('card', '4111111111111112'), MapEntry('note', 'a\nb=c')],
      files: [(field: 'photo', filename: 'a "b".png', length: 3)],
    );
    const type = 'multipart/form-data';

    test('goes to the panel as fields and is lines for people', () {
      final entry = network.start(method: 'POST', url: url, source: 'dio', body: form)!.entry;
      expect(entry.requestBody, 'card=4111111111111112\nnote=a\nb=c\nphoto=@a "b".png (3 bytes)');
      final wire = entry.toWire();
      expect(wire['requestPayload'], [
        ['card', '4111111111111112'],
        ['note', 'a\nb=c'],
        ['photo', '(file name="a %22b%22.png" size=3)'],
      ]);
      expect(wire['postData'], entry.requestBody);
      expect(wire['requestHeader'], [
        ['content-type', type],
      ]);
    });

    test('what the redactor of the app hides is hidden in the fields too', () {
      LogSpyRuntime.reset();
      final runtime = LogSpyRuntime.forTest(LogSpyConfig(
        enabled: true,
        server: 'srv:1',
        capture: LogSpyCapture(redactor: (body, _) => body.replaceAll(RegExp(r'\d{16}'), '<card>')),
      ));
      final entry =
          runtime.network.start(method: 'POST', url: url, source: 'dio', body: form)!.entry;
      expect((entry.toWire()['requestPayload']! as List).first, ['card', '<card>']);
      expect(jsonEncode(entry.toWire()), isNot(contains('4111')));
      expect((entry.toWire()['requestPayload']! as List).last,
          ['photo', '(file name="a %22b%22.png" size=3)']);
    });

    test('over the limit keeps the start of the redacted lines', () {
      LogSpyRuntime.reset();
      final runtime = LogSpyRuntime.forTest(const LogSpyConfig(
        enabled: true,
        server: 'srv:1',
        capture: LogSpyCapture(maxBodyBytes: 30),
      ));
      final entry =
          runtime.network.start(method: 'POST', url: url, source: 'dio', body: form)!.entry;
      expect(entry.requestForm, isNull);
      expect(entry.requestBody, startsWith('card='));
      expect(entry.requestTruncated!.kept, lessThanOrEqualTo(30));
    });

    test('over the limit with no preview is only a note', () {
      LogSpyRuntime.reset();
      final runtime = LogSpyRuntime.forTest(const LogSpyConfig(
        enabled: true,
        server: 'srv:1',
        capture: LogSpyCapture(maxBodyBytes: 20, bodyPreviewBytes: 0),
      ));
      final entry =
          runtime.network.start(method: 'POST', url: url, source: 'dio', body: form)!.entry;
      expect(entry.requestForm, isNull);
      expect(entry.toWire()['requestPayload'], startsWith('(text, '));
    });
  });

  group('describeBody', () {
    test('null and strings', () {
      expect(NetworkRecorder.describeBody(null, max: 10), isNull);
      expect(NetworkRecorder.describeBody('abc', max: 10), 'abc');
      expect(
          NetworkRecorder.describeBody('abcdefghijk', max: 10), '(text, 11 chars, over the limit)');
    });

    test('json values', () {
      expect(NetworkRecorder.describeBody({'a': 1}, max: 100), '{"a":1}');
      expect(NetworkRecorder.describeBody([1, 'b'], max: 100), '[1,"b"]');
      expect(NetworkRecorder.describeBody({'a': 'x' * 50}, max: 10), startsWith('(json, '));
      expect(NetworkRecorder.describeBody({'o': Object()}, max: 100), contains('Instance of'));
    });

    test(
      'a decoded json list of ints is json, not bytes',
      () {
        // jsonDecode (and Dio's JSON transformer) returns List<dynamic>,
        // which is not a List<int>, so it is described as JSON. Real byte
        // bodies (ResponseType.bytes, Uint8List) are List<int>.
        expect(NetworkRecorder.describeBody(jsonDecode('[1,2]'), max: 100), '[1,2]');
      },
    );

    test('streams and other objects', () {
      expect(NetworkRecorder.describeBody(const Stream<List<int>>.empty(), max: 10), '(stream)');
      expect(NetworkRecorder.describeBody(42, max: 10), '42');
    });

    test('bytes with a json content type decode to text', () {
      expect(
        NetworkRecorder.describeBody(utf8.encode('{"é":1}'),
            contentType: 'application/json; charset=utf-8', max: 100),
        '{"é":1}',
      );
    });
  });

  group('describeBytes', () {
    test('text types and an unknown type decode as utf8', () {
      for (final type in [
        null,
        '',
        'text/plain',
        'application/xml',
        'application/javascript',
        'application/x-www-form-urlencoded'
      ]) {
        expect(NetworkRecorder.describeBytes(utf8.encode('héllo'), contentType: type, max: 100),
            'héllo',
            reason: '$type');
      }
    });

    test('malformed utf8 is lossy for a known type and binary for an unknown one', () {
      final bad = [0xff, 0xfe, 0x41];
      expect(
          NetworkRecorder.describeBytes(bad, contentType: 'text/plain', max: 100), contains('A'));
      expect(NetworkRecorder.describeBytes(bad, max: 100), '(binary, 3 B)');
    });

    test('a small image becomes a data url', () {
      final bytes = [1, 2, 3, 4];
      expect(
        NetworkRecorder.describeBytes(bytes, contentType: 'image/png; foo=bar', max: 1000),
        'data:image/png;base64,${base64Encode(bytes)}',
      );
    });

    test('a large image is described by size', () {
      final bytes = List.filled(600 * 1024, 1);
      expect(NetworkRecorder.describeBytes(bytes, contentType: 'image/jpeg', max: 4 * 1024 * 1024),
          '(image, 600.0 KB)');
    });

    test('binary types get a size note', () {
      expect(
          NetworkRecorder.describeBytes([1, 2, 3],
              contentType: 'application/octet-stream', max: 100),
          '(binary, 3 B)');
      expect(
          NetworkRecorder.describeBytes(List.filled(2048, 0),
              contentType: 'application/pdf', max: 5000),
          '(binary, 2.0 KB)');
      expect(
          NetworkRecorder.describeBytes(List.filled(3 * 1024 * 1024, 0),
              contentType: 'application/zip', max: 4 * 1024 * 1024),
          '(binary, 3.0 MB)');
    });

    test('over the limit gives a size note', () {
      String note(String? type) =>
          NetworkRecorder.describeBytes(List.filled(11, 65), contentType: type, max: 10);
      expect(note('text/plain'), '(text, 11 B, over the limit)');
      expect(note(null), '(text, 11 B, over the limit)');
      expect(note('image/png'), '(image, 11 B)');
      expect(note('application/zip'), '(binary, 11 B)');
    });
  });

  group('LogSpyNetworkCall', () {
    LogSpyNetworkCall open({String method = 'GET'}) =>
        network.start(method: method, url: url, source: 'io')!;

    test('headers sets status, redacts and reads the content type', () {
      final call = open();
      call.headers(
        status: 404,
        headers: const [
          MapEntry('Content-Type', 'application/json'),
          MapEntry('Set-Cookie', 'a=b')
        ],
      );
      final e = call.entry;
      expect(e.status, 404);
      expect(e.statusText, 'Not Found');
      expect(e.readyState, 2);
      expect(e.contentType, 'application/json');
      expect({for (final h in e.responseHeaders) h.key: h.value}['Set-Cookie'], '<redacted>');
      expect(e.revision, 2);
      expect(e.isDone, isFalse);
    });

    test('explicit status text wins and unknown codes have none', () {
      final call = open();
      call.headers(status: 299, statusText: 'Custom');
      expect(call.entry.statusText, 'Custom');
      final other = open();
      other.headers(status: 299);
      expect(other.entry.statusText, '');
    });

    test('complete with a json body', () {
      final call = open();
      call.complete(
        body: utf8.encode('{"ok":true}'),
        status: 200,
        headers: const [MapEntry('content-type', 'application/json')],
      );
      final e = call.entry;
      expect(e.isDone, isTrue);
      expect(e.status, 200);
      expect(e.statusText, 'OK');
      expect(e.responseBody, '{"ok":true}');
      expect(e.endTime, isNotNull);
      expect(e.duration, isNotNull);
      expect(runtime.recorder.length, greaterThan(0));
    });

    test('complete with a text string and a decoded json value', () {
      final text = open()..complete(body: 'plain', status: 200);
      expect(text.entry.responseBody, 'plain');
      final json = open()
        ..complete(body: {
          'a': [1, 2]
        }, status: 200);
      expect(json.entry.responseBody, '{"a":[1,2]}');
    });

    test('complete with an image body is a data url', () {
      final call = open();
      call.complete(
        body: [137, 80, 78, 71],
        status: 200,
        headers: const [MapEntry('Content-Type', 'image/png')],
      );
      expect(call.entry.responseBody, 'data:image/png;base64,iVBORw==');
    });

    test('complete with a binary body is a size note', () {
      final call = open();
      call.complete(
        body: [0, 1, 2],
        status: 200,
        headers: const [MapEntry('Content-Type', 'application/octet-stream')],
      );
      expect(call.entry.responseBody, '(binary, 3 B)');
    });

    test('oversize flag says Exceed maximum limit', () {
      final call = open()..complete(oversize: true, status: 200);
      expect(call.entry.responseBody, '');
      expect(call.entry.responseReason, 'Exceed maximum limit');
      expect(call.entry.isDone, isTrue);
    });

    test('a body over maxBodyBytes says Exceed maximum limit', () {
      final r = LogSpyRuntime.forTest(_config(capture: const LogSpyCapture(maxBodyBytes: 8)));
      final call = r.network.start(method: 'GET', url: url, source: 'io')!;
      call.complete(body: List.filled(9, 65), status: 200);
      expect(call.entry.responseBody, '');
      expect(call.entry.responseReason, 'Exceed maximum limit');
      final s = r.network.start(method: 'GET', url: url, source: 'io')!;
      s.complete(body: 'x' * 9, status: 200);
      expect(s.entry.responseReason, 'Exceed maximum limit');
      expect(jsonEncode(s.entry.toWire()), contains('"responseReason":"Exceed maximum limit"'));
    });

    test('only the first complete or fail counts', () {
      final call = open();
      call.complete(body: 'first', status: 200);
      final revision = call.entry.revision;
      call.complete(body: 'second', status: 500);
      call.fail('late');
      call.headers(status: 503);
      expect(call.entry.responseBody, 'first');
      expect(call.entry.status, 200);
      expect(call.entry.error, isNull);
      expect(call.entry.revision, revision);

      final failed = open()..fail('boom');
      failed.complete(body: 'x', status: 200);
      expect(failed.entry.error, 'boom');
      expect(failed.entry.responseBody, isNull);
    });

    test('fail without a status marks it Failed', () {
      final call = open()..fail(const FormatException('bad'));
      final e = call.entry;
      expect(e.error, contains('bad'));
      expect(e.status, 0);
      expect(e.statusText, 'Failed');
      expect(e.responseReason, contains('bad'));
      expect(e.isDone, isTrue);
      expect(e.isFailed, isTrue);
    });

    test('fail after headers keeps the status', () {
      final call = open()..headers(status: 500);
      call.fail('cut off');
      expect(call.entry.status, 500);
      expect(call.entry.statusText, 'Internal Server Error');
    });

    test('a response that breaks off is failed for everyone, not 200 OK', () {
      final call = open()..headers(status: 200, headers: const [MapEntry('etag', '"1"')]);
      call.fail('Connection closed while receiving data');
      expect(call.entry.isFailed, isTrue);
      final wire = call.entry.toWire();
      expect(wire['status'], 0);
      expect(wire['statusText'], 'Failed');
      expect(wire['responseReason'], 'Connection closed while receiving data (after 200 OK)');
      expect(wire['responseHeader'], [
        ['etag', '"1"'],
      ]);
      expect(wire['readyState'], 4);
    });

    test('an error status stays as it is when the client throws for it', () {
      final call = open()..fail('DioException [bad response]', status: 404);
      expect(call.entry.toWire()['status'], 404);
      expect(call.entry.toWire()['responseReason'], 'DioException [bad response]');
    });

    test('requestBody replaces the body until done', () {
      final call = open(method: 'POST');
      call.requestBody({'late': true});
      expect(call.entry.requestBody, '{"late":true}');
      call.complete(status: 200);
      call.requestBody('ignored');
      expect(call.entry.requestBody, '{"late":true}');
    });

    test('a paused runtime only marks a running request finished, without the body', () {
      final call = open();
      final before = runtime.socket.historyLength;
      runtime.paused = true;
      call.headers(status: 200);
      expect(runtime.socket.historyLength, before);
      call.complete(body: 'x', status: 200);
      expect(runtime.socket.historyLength, before + 1);
      expect(call.entry.isDone, isTrue);
      expect(call.entry.responseBody, isNull);
    });
  });
}
