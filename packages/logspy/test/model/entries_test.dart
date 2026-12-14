import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/model/entries.dart';

LogSpyNetworkEntry _req({String? contentType, int status = 0, int readyState = 1, String? error}) {
  return LogSpyNetworkEntry(
    id: 'r1',
    method: 'GET',
    url: Uri.parse('https://x.test/a'),
    startTime: DateTime.fromMillisecondsSinceEpoch(1000),
    source: 'io',
  )
    ..contentType = contentType
    ..status = status
    ..readyState = readyState
    ..error = error;
}

void main() {
  group('LogSpyLogEntry.isError', () {
    LogSpyLogEntry entry(LogSpyLevel level, LogSpySource source) => LogSpyLogEntry(
          id: 'i',
          time: DateTime(2024),
          level: level,
          text: 't',
          source: source,
        );

    test('error level, flutter errors and uncaught errors', () {
      expect(entry(LogSpyLevel.error, LogSpySource.print).isError, isTrue);
      expect(entry(LogSpyLevel.warn, LogSpySource.flutterError).isError, isTrue);
      expect(entry(LogSpyLevel.log, LogSpySource.uncaughtError).isError, isTrue);
    });

    test('other entries are not errors', () {
      expect(entry(LogSpyLevel.warn, LogSpySource.api).isError, isFalse);
      expect(entry(LogSpyLevel.log, LogSpySource.print).isError, isFalse);
    });

    test('level wire names match the panel', () {
      expect(LogSpyLevel.values.map((l) => l.wireName), ['debug', 'log', 'info', 'warn', 'error']);
    });
  });

  group('LogSpyNetworkEntry', () {
    test('starts opened and pending', () {
      final e = _req();
      expect(e.status, 0);
      expect(e.statusText, 'Pending');
      expect(e.readyState, 1);
      expect(e.isDone, isFalse);
      expect(e.duration, isNull);
      expect(e.revision, 0);
    });

    test('kind from content type', () {
      expect(_req(contentType: 'image/png').kind, LogSpyNetworkKind.image);
      expect(_req(contentType: 'video/mp4').kind, LogSpyNetworkKind.media);
      expect(_req(contentType: 'audio/mpeg').kind, LogSpyNetworkKind.media);
      expect(_req(contentType: 'font/woff2').kind, LogSpyNetworkKind.media);
      expect(_req(contentType: 'application/json; charset=utf-8').kind, LogSpyNetworkKind.api);
      expect(_req(contentType: 'text/html').kind, LogSpyNetworkKind.api);
      expect(_req(contentType: 'application/xml').kind, LogSpyNetworkKind.api);
      expect(_req(contentType: 'application/x-www-form-urlencoded').kind, LogSpyNetworkKind.api);
      expect(_req().kind, LogSpyNetworkKind.api);
      expect(_req(contentType: 'application/pdf').kind, LogSpyNetworkKind.other);
      expect(_req(contentType: 'application/octet-stream').kind, LogSpyNetworkKind.other);
    });

    test('isFailed', () {
      expect(_req(status: 200, readyState: 4).isFailed, isFalse);
      expect(_req(status: 404, readyState: 4).isFailed, isTrue);
      expect(_req(status: 0, readyState: 4).isFailed, isTrue);
      expect(_req(status: 200, readyState: 4, error: 'x').isFailed, isTrue);
      expect(_req(status: 500, readyState: 2).isFailed, isFalse); // not done yet
    });

    test('toWire for an open request', () {
      final wire = _req().toWire();
      expect(wire['id'], 'r1');
      expect(wire['method'], 'GET');
      expect(wire['url'], 'https://x.test/a');
      expect(wire['readyState'], 1);
      expect(wire['startTime'], 1000);
      expect(wire['endTime'], 0);
      expect(wire['costTime'], 0);
      expect(wire['response'], '');
      expect(wire['responseHeader'], isNull);
      expect(wire['responseType'], 'text');
      expect(wire['requestHeader'], isEmpty);
    });

    test('toWire for a finished request', () {
      final e = _req(contentType: 'image/png', status: 200, readyState: 4)
        ..requestHeaders.add(const MapEntry('A', 'b'))
        ..requestBody = 'req'
        ..responseHeaders = const [MapEntry('Content-Type', 'image/png')]
        ..responseBody = 'data:image/png;base64,AA=='
        ..endTime = DateTime.fromMillisecondsSinceEpoch(1250);
      final wire = e.toWire();
      expect(wire['requestHeader'], [
        ['A', 'b'],
      ]);
      expect(wire['responseHeader'], [
        ['Content-Type', 'image/png'],
      ]);
      expect(wire['requestPayload'], 'req');
      expect(wire['postData'], 'req');
      expect(wire['responseType'], 'blob');
      expect(wire['costTime'], 250);
      expect(wire['endTime'], 1250);
      expect(wire['status'], 200);
    });
  });

  group('LogSpyRouteEntry.toMarker', () {
    test('joins fields with the unit separator', () {
      final entry = LogSpyRouteEntry(
        time: DateTime.fromMillisecondsSinceEpoch(1700000000000),
        operation: 'push',
        kind: 'page',
        name: 'Home',
        address: '/home',
      );
      expect(entry.toMarker(), '[ROUTE]\x1fpush\x1fpage\x1fHome\x1f/home\x1f\x1f1700000000000');
      expect(entry.toMarker().split('\x1f'),
          ['[ROUTE]', 'push', 'page', 'Home', '/home', '', '1700000000000']);
    });

    test('address defaults to empty', () {
      final entry = LogSpyRouteEntry(
          time: DateTime.fromMillisecondsSinceEpoch(5),
          operation: 'pop',
          kind: 'dialog',
          name: 'D');
      expect(entry.toMarker(), '[ROUTE]\x1fpop\x1fdialog\x1fD\x1f\x1f\x1f5');
    });
  });
}
