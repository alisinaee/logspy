import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/protocol/messages.dart';

void main() {
  group('makeMessage', () {
    test('adds role client and a data id', () {
      final message = makeMessage('console', {'logType': 'log'});
      expect(message['role'], 'client');
      expect(message['type'], 'console');
      final data = message['data']! as Map<String, Object?>;
      expect(data['id'], isA<String>());
      expect((data['id']! as String), isNotEmpty);
      expect(data['logType'], 'log');
    });

    test('ids differ between messages', () {
      final a = makeMessage('x', {})['data']! as Map;
      final b = makeMessage('x', {})['data']! as Map;
      expect(a['id'], isNot(b['id']));
    });

    test('the payload id wins over the generated one', () {
      final message = makeMessage('network', {'id': 'req-1'});
      expect((message['data']! as Map)['id'], 'req-1');
    });

    test('withId false leaves data without an id', () {
      final message = makeMessage('atom-detail-1', {'a': 1}, withId: false);
      expect(message['data'], {'a': 1});
    });
  });

  group('frames', () {
    test('broadcast wraps the message', () {
      final message = makeMessage('console', {'a': 1}, withId: false);
      expect(broadcastFrame(message), {
        'type': 'broadcast',
        'content': {'data': message},
      });
    });

    test('unicast carries from and to', () {
      final message = makeMessage('system', {}, withId: false);
      final from = {'address': 'me'};
      final to = {'address': 'them'};
      expect(unicastFrame(message, from, to), {
        'type': 'message',
        'content': {'data': message, 'from': from, 'to': to},
      });
    });

    test('unicast allows null peers', () {
      final frame = unicastFrame({'type': 't'}, null, null);
      expect((frame['content']! as Map)['from'], isNull);
      expect((frame['content']! as Map)['to'], isNull);
    });
  });

  group('interactive types', () {
    test('listed types are interactive', () {
      for (final type in [
        'debug',
        'refresh',
        'atom-detail',
        'atom-getter',
        'debugger-online',
        'database-pagination',
      ]) {
        expect(isInteractiveType(type), isTrue, reason: type);
      }
    });

    test('atom-detail-<id> and atom-getter-<id> are interactive', () {
      expect(isInteractiveType('atom-detail-abc'), isTrue);
      expect(isInteractiveType('atom-getter-abc'), isTrue);
    });

    test('everything else is not', () {
      for (final type in [
        'console',
        'network',
        'client-info',
        '',
        'Refresh',
        'atom',
        'detail-atom'
      ]) {
        expect(isInteractiveType(type), isFalse, reason: type);
      }
    });
  });
}
