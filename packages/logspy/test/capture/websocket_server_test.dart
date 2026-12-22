// Pass-through against a real WebSocket server on localhost.
@TestOn('vm')
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/capture/network/websocket_channel.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/websocket_entry.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../support/fake_server.dart';

void main() {
  late FakeServer server;

  setUpAll(() {
    // Installs the dart:io capture before dart:io makes its WebSocket client.
    LogSpyRuntime.ensure(const LogSpyConfig(enabled: true, server: 'localhost:1'));
  });
  setUp(() async => server = await FakeServer.start());
  tearDown(() async => server.close());
  tearDownAll(LogSpyRuntime.reset);

  test('echo, binary, protocol, server close; one row only', () async {
    final runtime = LogSpyRuntime.instance!;
    final url = Uri.parse('ws://${server.address}/echo?pwd=SECRET');
    final channel = LogSpyWebSocketChannel(
      WebSocketChannel.connect(url, protocols: ['chat']),
      url: url,
    );
    await channel.ready;
    expect(channel.protocol, 'chat');
    expect(channel.closeCode, isNull);
    final got = <Object?>[];
    final done = channel.stream.listen(got.add).asFuture<void>();
    channel.sink.add('hello');
    channel.sink.add([9, 8, 7]);
    channel.sink.add('bye');
    await done;
    expect(got, [
      'hello',
      [9, 8, 7],
    ]);
    expect(channel.closeCode, 4001);
    expect(channel.closeReason, 'told to');

    final entry = runtime.store.requests.single as LogSpyWebSocketEntry;
    expect(entry.messages.map((m) => '${m.direction} ${m.data}'), [
      'send hello',
      'send [binary 3 bytes]',
      'send bye',
      'receive hello',
      'receive [binary 3 bytes]',
    ]);
    expect(entry.toWire()['status'], 4001);
    expect('${entry.url}', isNot(contains('SECRET')));
  });

  test('pausing the stream holds messages back', () async {
    final url = Uri.parse('ws://${server.address}/echo');
    final channel = LogSpyWebSocketChannel(WebSocketChannel.connect(url), url: url);
    final got = <Object?>[];
    final sub = channel.stream.listen(got.add)..pause();
    channel.sink.add('x');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(got, isEmpty);
    sub.resume();
    await until(() => got.isNotEmpty);
    await sub.cancel();
    await channel.sink.close(1000);
  });

  test('a refused connection errors the stream and ready', () async {
    final closed = await FakeServer.start();
    final url = Uri.parse('ws://${closed.address}/x');
    await closed.close();
    final channel = LogSpyWebSocketChannel(WebSocketChannel.connect(url), url: url);
    final errors = <Object>[];
    // asFuture would take over onError.
    final done = Completer<void>();
    channel.stream.listen((_) {}, onError: errors.add, onDone: done.complete);
    await expectLater(channel.ready, throwsA(isA<WebSocketChannelException>()));
    await done.future;
    expect(errors.single, isA<WebSocketChannelException>());
  });
}
