import 'package:logspy_mcp/client.dart';
import 'package:test/test.dart';

Map<String, Object?> _socket(int status, {int readyState = 4, String? text}) =>
    {
      'id': 's',
      'method': 'GET',
      'url': 'wss://api.test/live',
      'requestType': 'websocket',
      'readyState': readyState,
      'status': status,
      'statusText': text,
    };

void main() {
  test('a WebSocket has no HTTP status', () {
    for (final (row, label, failed) in [
      (_socket(0, readyState: 0), 'pending', false),
      (_socket(101, readyState: 1), 'open', false),
      (_socket(200), 'open', false),
      (_socket(1000), 'closed 1000', false),
      (_socket(1001), 'closed 1001', false),
      (_socket(1005), 'closed 1005', false),
      (_socket(1006), 'closed 1006', true),
      (_socket(4000), 'closed 4000', true),
      (_socket(400), 'ERR', true),
    ]) {
      expect(statusLabel(row), label);
      expect(isFailed(row), failed, reason: label);
      expect(requestJson(row), containsPair('failed', failed));
      expect(requestJson(row), containsPair('type', 'websocket'));
      final line = networkLine(row);
      expect(line, contains(' WS $label '));
      expect(line.contains('FAILED'), failed, reason: line);
    }
    expect(
      describeRequest(_socket(4000, text: 'server said bye')),
      allOf(
        startsWith('WS wss://api.test/live\n'),
        contains('status: closed 4000 server said bye\n'),
      ),
    );
  });

  test('other requests stay as they are', () {
    final row = {..._socket(500), 'requestType': 'fetch'};
    expect(networkLine(row), contains(' GET 500 '));
    expect(isFailed(row), isTrue);
    expect(isFailed({...row, 'status': 0}), isTrue);
    expect(statusLabel({...row, 'status': 0}), 'ERR');
    expect(isFailed({...row, 'status': 200}), isFalse);
  });
}
