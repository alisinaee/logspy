import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logspy/src/transport/room.dart';

void main() {
  group('LogSpyEndpoints', () {
    test('strips a scheme and trailing slashes', () {
      expect(LogSpyEndpoints('http://10.0.0.2:6752/', ssl: false).server, '10.0.0.2:6752');
      expect(
          LogSpyEndpoints('HTTPS://logspy.example.com//', ssl: true).server, 'logspy.example.com');
      expect(LogSpyEndpoints('wss://a.b', ssl: true).server, 'a.b');
      expect(LogSpyEndpoints('  host:1  ', ssl: false).server, 'host:1');
    });

    test('ssl picks https and wss', () {
      final plain = LogSpyEndpoints('h:1', ssl: false);
      final secure = LogSpyEndpoints('h:1', ssl: true);
      expect(plain.httpBase, 'http://h:1');
      expect(plain.wsBase, 'ws://h:1');
      expect(secure.httpBase, 'https://h:1');
      expect(secure.wsBase, 'wss://h:1');
    });

    test('createRoom url carries name, group and title', () {
      final url = LogSpyEndpoints('h:1', ssl: false)
          .createRoom(name: 'ios/17 logspy/1', project: 'shop', title: 'My App');
      expect(url.scheme, 'http');
      expect(url.host, 'h');
      expect(url.port, 1);
      expect(url.path, '/api/v1/room/create');
      expect(url.queryParameters, {'name': 'ios/17 logspy/1', 'group': 'shop', 'title': 'My App'});
    });

    test('joinRoom url without a secret', () {
      final url = LogSpyEndpoints('h:1', ssl: true).joinRoom('room-1');
      expect(url.scheme, 'wss');
      expect(url.path, '/api/v1/ws/room/join');
      final q = url.queryParameters;
      expect(q['address'], 'room-1');
      expect(q['userId'], 'Client');
      expect(q['forceCreate'], 'true');
      expect(q['useSecret'], 'false');
      expect(q['secret'], '');
      expect(q['name'], startsWith('client:'));
    });

    test('joinRoom url with a secret', () {
      final q =
          LogSpyEndpoints('h:1', ssl: false).joinRoom('r', secret: 's3 cret&').queryParameters;
      expect(q['useSecret'], 'true');
      expect(q['secret'], 's3 cret&');
    });

    test('an empty secret does not turn useSecret on', () {
      final q = LogSpyEndpoints('h:1', ssl: false).joinRoom('r', secret: '').queryParameters;
      expect(q['useSecret'], 'false');
    });

    test('uploadLog url passes the query', () {
      final url = LogSpyEndpoints('h:1', ssl: false).uploadLog({'project': 'a b', 'remark': 'x&y'});
      expect(url.path, '/api/v1/log/upload');
      expect(url.queryParameters, {'project': 'a b', 'remark': 'x&y'});
    });

    test('debugLink encodes address and group', () {
      final link =
          LogSpyEndpoints('h:1', ssl: false).debugLink(address: 'a/b c', project: 'my proj');
      expect(link, 'http://h:1/#/devtools?address=a%2Fb+c&group=my+proj');
      // The panel routes by hash, so the query is inside the fragment.
      final parsed = Uri.parse(Uri.parse(link).fragment);
      expect(parsed.queryParameters['address'], 'a/b c');
      expect(parsed.queryParameters['group'], 'my proj');
    });

    test('debugLink of a locked room opens the device list', () {
      final link = LogSpyEndpoints('h:1', ssl: false)
          .debugLink(address: 'room-1', project: 'p', locked: true);
      expect(link, 'http://h:1/#/room-list');
    });

    test('owns matches host with port, and host alone', () {
      final e = LogSpyEndpoints('10.0.0.2:6752', ssl: false);
      expect(e.owns(Uri.parse('http://10.0.0.2:6752/api/v1/x')), isTrue);
      expect(e.owns(Uri.parse('ws://10.0.0.2:6752/x')), isTrue);
      expect(e.owns(Uri.parse('http://10.0.0.2:8080/x')), isFalse);
      expect(e.owns(Uri.parse('http://example.com/x')), isFalse);
    });

    test('owns only its own port when the address has none', () {
      final tls = LogSpyEndpoints('dev.example.com', ssl: true);
      expect(tls.owns(tls.joinRoom('abc')), isTrue);
      expect(tls.owns(Uri.parse('https://dev.example.com/api')), isTrue);
      expect(tls.owns(Uri.parse('https://dev.example.com:443/api')), isTrue);
      // What dart:io opens for a WebSocket without a port.
      expect(tls.owns(Uri(scheme: 'https', host: 'dev.example.com', port: 0)), isTrue);
      expect(tls.owns(Uri.parse('https://dev.example.com:8443/api')), isFalse);
      expect(tls.owns(Uri.parse('http://dev.example.com/api')), isFalse);
      expect(tls.owns(Uri.parse('https://other.example.com/api')), isFalse);

      final plain = LogSpyEndpoints('dev.example.com:80', ssl: false);
      expect(plain.owns(plain.joinRoom('abc')), isTrue);
      expect(plain.owns(Uri.parse('http://dev.example.com/api')), isTrue);
      expect(plain.owns(Uri(scheme: 'http', host: 'dev.example.com', port: 0)), isTrue);
      expect(plain.owns(Uri.parse('http://dev.example.com:8080/api')), isFalse);
      expect(plain.owns(Uri.parse('https://dev.example.com/api')), isFalse);
    });
  });

  group('createRoom', () {
    final endpoints = LogSpyEndpoints('h:1', ssl: false);

    Future<LogSpyRoom> create(http.Client client, {String? secret}) =>
        createRoom(client, endpoints, name: 'n', project: 'p', title: 't', secret: secret);

    test('posts and reads the room address', () async {
      late http.Request seen;
      final client = MockClient((request) async {
        seen = request;
        return http.Response(
            jsonEncode({
              'data': {'address': 'abc', 'name': 'srv-name'}
            }),
            200);
      });
      final room = await create(client, secret: 'pw');
      expect(room.address, 'abc');
      expect(room.name, 'srv-name');
      expect(seen.method, 'POST');
      expect(seen.url.path, '/api/v1/room/create');
      expect(seen.url.queryParameters['group'], 'p');
      expect(jsonDecode(seen.body), {'useSecret': true, 'secret': 'pw'});
    });

    test('falls back to the given name', () async {
      final client = MockClient((_) async => http.Response(
          jsonEncode({
            'data': {'address': 'abc'}
          }),
          200));
      expect((await create(client)).name, 'n');
    });

    test('a non-2xx status throws StateError', () async {
      final client = MockClient((_) async => http.Response('no', 500));
      await expectLater(create(client), throwsA(isA<StateError>()));
    });

    test('a body without an address throws FormatException', () async {
      for (final body in ['{}', '{"data":{}}', '{"data":{"address":""}}', '[]']) {
        final client = MockClient((_) async => http.Response(body, 200));
        await expectLater(create(client), throwsA(isA<FormatException>()), reason: body);
      }
    });

    test('invalid json throws FormatException', () async {
      final client = MockClient((_) async => http.Response('<html>', 200));
      await expectLater(create(client), throwsA(isA<FormatException>()));
    });
  });
}
