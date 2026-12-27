import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/integration.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/eventsource_entry.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(LogSpyRuntime.reset);

  test('startEventStream records SSE events matching eventsource wire format', () {
    SharedPreferences.setMockInitialValues({});
    final runtime = LogSpyRuntime.forTest(
      const LogSpyConfig(enabled: true, server: 'localhost:1'),
      activate: true,
    );

    final stream = LogSpyIntegration.startEventStream(
      url: Uri.parse('https://api.example.com/v1/chat/stream'),
    );
    expect(stream, isNotNull);
    stream!
      ..open(status: 200)
      ..addEvent('{"delta":"hello"}', id: 'evt-1', event: 'chunk')
      ..addEvent('{"token":"super-secret"}', id: 'evt-2')
      ..close();

    final entry = runtime.store.requests.single as LogSpyEventSourceEntry;
    expect(entry.messages, hasLength(2));
    expect(entry.messages.first.id, 'evt-1');
    expect(entry.messages.first.event, 'chunk');
    expect(entry.messages.last.data, contains('<redacted>'));
    expect(entry.isPending, isFalse);
    expect(entry.isFailed, isFalse);
    expect(entry.toWire()['requestType'], 'eventsource');
  });
}
