@TestOn('vm')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/cli/server_address.dart';
import 'package:logspy/src/transport/room.dart';

// A server behind a reverse-proxy path, such as example.com/logspy.
void main() {
  group('LogSpyEndpoints with a path', () {
    final endpoints = LogSpyEndpoints('https://example.com/logspy/', ssl: true);

    test('keeps the path in every URL', () {
      expect(endpoints.server, 'example.com/logspy');
      expect(
        endpoints.createRoom(name: 'n', project: 'p', title: 't').toString(),
        startsWith('https://example.com/logspy/api/v1/room/create?'),
      );
      expect(endpoints.joinRoom('a').toString(),
          startsWith('wss://example.com/logspy/api/v1/ws/room/join?'));
      expect(endpoints.uploadLog({}).path, '/logspy/api/v1/log/upload');
      expect(endpoints.debugLink(address: 'a', project: 'p'),
          startsWith('https://example.com/logspy/#/devtools?'));
      expect(endpoints.debugLink(address: 'a', project: 'p', locked: true),
          'https://example.com/logspy/#/room-list');
    });

    test('owns only its own traffic', () {
      expect(endpoints.owns(Uri.parse('https://example.com/logspy/api/v1/room/list')), isTrue);
      expect(endpoints.owns(Uri.parse('https://example.com/logspy')), isTrue);
      expect(endpoints.owns(Uri.parse('https://example.com/api/users')), isFalse);
      expect(endpoints.owns(Uri.parse('https://example.com/logspyx/a')), isFalse);
      expect(endpoints.owns(Uri.parse('https://other.com/logspy/a')), isFalse);
    });

    test('without a path, owns the host and port', () {
      final plain = LogSpyEndpoints('192.168.1.4:6752', ssl: false);
      expect(plain.owns(Uri.parse('http://192.168.1.4:6752/api/v1/room/list')), isTrue);
      expect(plain.owns(Uri.parse('http://192.168.1.4:8080/api')), isFalse);
      expect(plain.owns(Uri.parse('http://192.168.1.5:6752/api')), isFalse);
    });
  });

  group('ServerAddress with a path', () {
    test('keeps the path for setup and doctor', () {
      final address = ServerAddress.tryParse('https://example.com/logspy/')!;
      expect(address.host, 'example.com');
      expect(address.port, isNull);
      expect(address.basePath, '/logspy');
      expect(address.hostPort, 'example.com/logspy');
      expect(address.uri('https', '/api/v1/room/list').toString(),
          'https://example.com/logspy/api/v1/room/list');
    });

    test('plain addresses are unchanged', () {
      final address = ServerAddress.tryParse('10.0.0.2:6752')!;
      expect(address.basePath, '');
      expect(address.hostPort, '10.0.0.2:6752');
    });
  });
}
