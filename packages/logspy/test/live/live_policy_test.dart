// Talks to a real LOGSPY server whose privacy rules were saved with the field
// name `iban` and the pattern `phone`. Skipped unless LOGSPY_E2E_POLICY_SERVER
// is set, for example:
//   LOGSPY_E2E_POLICY_SERVER=localhost:6790 flutter test test/live
@Tags(['live'])
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:web_socket_channel/io.dart';

final String? server = Platform.environment['LOGSPY_E2E_POLICY_SERVER'];

void main() {
  setUpAll(() => HttpOverrides.global = null);
  tearDown(LogSpyRuntime.reset);

  test('the rules saved on the server hide what the debugger receives', () async {
    final runtime = LogSpyRuntime.forTest(
      LogSpyConfig(enabled: true, server: server!, project: 'logspy-e2e', title: 'policy test'),
      activate: true,
    );
    runtime.socket.start('macos/15.2 logspy/${LogSpy.version}');
    await _until(() => runtime.socket.state.value == LogSpyConnection.online);
    expect(int.parse(runtime.roomTags()['privacy']!), greaterThan(0));

    final debugger = IOWebSocketChannel.connect(Uri.parse(
      'ws://$server/api/v1/ws/room/join?address=${runtime.socket.room!.address}'
      '&name=debugger&userId=Debugger&forceCreate=false',
    ));
    final frames = StringBuffer();
    final sub = debugger.stream.listen(frames.write);
    await debugger.ready;
    runtime.emitLog(
      level: LogSpyLevel.info,
      parts: ['iban=FAKE-IBAN-1 call 09123456789 token=FAKE-TOKEN-1 marker-end'],
      source: LogSpySource.api,
    );
    await _until(() => '$frames'.contains('marker-end'));
    expect('$frames', isNot(contains('FAKE-IBAN-1')));
    expect('$frames', isNot(contains('09123456789')));
    expect('$frames', isNot(contains('FAKE-TOKEN-1')));
    await sub.cancel();
    await debugger.sink.close();
  }, skip: server == null ? 'LOGSPY_E2E_POLICY_SERVER is not set' : null);
}

Future<void> _until(bool Function() done) async {
  final end = DateTime.now().add(const Duration(seconds: 15));
  while (!done()) {
    if (DateTime.now().isAfter(end)) fail('timed out');
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}
