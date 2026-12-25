import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/capture/network/websocket_channel.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/format/curl.dart';
import 'package:logspy/src/format/har.dart';
import 'package:logspy/src/model/websocket_entry.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../transport/fake_channel.dart';

final Uri _url = Uri.parse('wss://live.test/feed?token=SECRET');

LogSpyRuntime _on([LogSpyCapture capture = const LogSpyCapture()]) => LogSpyRuntime.forTest(
      LogSpyConfig(enabled: true, server: 'srv:1', capture: capture),
      activate: true,
    );

LogSpyWebSocketEntry _entry(LogSpyRuntime r) => r.store.requests.single as LogSpyWebSocketEntry;

void main() {
  tearDown(LogSpyRuntime.reset);

  test('LOGSPY off: the very stream and sink of the wrapped channel', () {
    final inner = FakeChannel();
    final channel = LogSpyWebSocketChannel(inner, url: _url);
    expect(channel.sink, same(inner.sink));
    expect(channel.ready, isA<Future<void>>());
  });

  test('ignored URLs are not recorded', () {
    final runtime = _on(const LogSpyCapture(ignoreUrls: ['live.test']));
    final inner = FakeChannel();
    expect(LogSpyWebSocketChannel(inner, url: _url).sink, same(inner.sink));
    expect(runtime.store.requests, isEmpty);
  });

  test('messages pass unchanged and are recorded redacted, with a direction', () async {
    final runtime = _on();
    final inner = FakeChannel();
    final channel = LogSpyWebSocketChannel(inner, url: _url);
    final got = <Object?>[];
    final errors = <Object>[];
    channel.stream.listen(got.add, onError: errors.add);
    await channel.ready;
    expect(_entry(runtime).status, 101);

    final bytes = [1, 2, 3];
    channel.sink.add('{"password":"SECRET"}');
    channel.sink.add(bytes);
    inner.serverSendRaw('{"access_token":"SECRET","n":1}');
    inner.serverSendRaw('a' * 30000);
    inner.serverError(StateError('boom ?token=SECRET'));
    await Future<void>.delayed(Duration.zero);

    expect(inner.rawSent, ['{"password":"SECRET"}', bytes]);
    expect(inner.rawSent[1], same(bytes));
    expect(got, ['{"access_token":"SECRET","n":1}', 'a' * 30000]);
    expect(errors.single, isA<StateError>());

    final entry = _entry(runtime);
    final messages = entry.messages.toList();
    expect(messages.map((m) => m.direction), ['send', 'send', 'receive', 'receive']);
    expect(messages[0].data, '{"password":"<redacted>"}');
    expect(messages[1].data, '[binary 3 bytes]');
    expect(messages[2].data, '{"access_token":"<redacted>","n":1}');
    expect(messages[3].data, '${'a' * 20000}… (cut)');
    expect(entry.toWire()['status'], 400);
    for (final text in [
      buildCurl(entry),
      describeRequest(entry),
      buildHar([entry])
    ]) {
      expect(text, isNot(contains('SECRET')));
    }
    expect(describeRequest(entry), contains('> [binary 3 bytes]'));
  });

  test('recorder items have the shape the panel merges', () async {
    final runtime = _on();
    final items = <String>[];
    runtime.recorder.onItem = (type, _, json) => items.add(json);
    final inner = FakeChannel();
    final channel = LogSpyWebSocketChannel(inner, url: _url);
    channel.sink.add('one');
    unawaited(channel.sink.close(1000, 'done'));
    expect(items, hasLength(2));
    expect(items[0], contains('"requestType":"websocket"'));
    expect(items[0], contains('"status":200'));
    expect(items[0], matches(r'"response":\{"type":"send","data":"one","timestamp":\d+\}'));
    expect(items[0], contains('"lastEventId":"1"'));
    expect(items[1], contains('"status":1000'));
    expect(items[1], contains('"response":null'));
    expect(items[1], contains('"statusText":"done"'));
    expect(_entry(runtime).isFailed, isFalse);
    expect(items.join(), isNot(contains('SECRET')));
  });

  test('tells how it ended', () async {
    for (final (code, reason, wire, line, failed) in const [
      (1000, null, 1000, 'Closed 1000', false),
      (1001, 'moving on', 1001, 'Closed 1001 moving on', false),
      (null, null, 1005, 'Closed 1005', false),
      (1011, null, 1011, 'Closed 1011', true),
      (4000, 'server said bye', 4000, 'Closed 4000 server said bye', true),
    ]) {
      final runtime = _on();
      final channel = LogSpyWebSocketChannel(FakeChannel(), url: _url);
      expect(_entry(runtime).isPending, isTrue);
      expect(_entry(runtime).statusLine, 'Pending');
      await channel.ready;
      expect(_entry(runtime).isPending, isFalse);
      expect(_entry(runtime).statusLine, 'Open');
      channel.sink.add('one');
      expect(_entry(runtime).statusLine, 'Open');
      expect(_entry(runtime).isFailed, isFalse);
      unawaited(channel.sink.close(code, reason));
      final entry = _entry(runtime);
      expect(entry.statusLine, line);
      expect(entry.isFailed, failed, reason: line);
      expect(entry.toWire()['status'], wire);
      expect(describeRequest(entry), contains('Status: $line\n'));
      LogSpyRuntime.reset();
    }
  });

  test('addStream records and forwards', () async {
    final runtime = _on();
    final inner = FakeChannel();
    final channel = LogSpyWebSocketChannel(inner, url: _url);
    await channel.sink.addStream(Stream.fromIterable(['a', 'b']));
    expect(inner.rawSent, ['a', 'b']);
    expect(_entry(runtime).messages.map((m) => m.data), ['a', 'b']);
  });

  test('a failed connection fails ready as before, and the row', () async {
    final runtime = _on();
    final channel = LogSpyWebSocketChannel(FakeChannel(failReady: true), url: _url);
    await expectLater(channel.ready, throwsStateError);
    expect(_entry(runtime).isFailed, isTrue);
  });

  test('at most 50 messages a second, with one line for the rest', () {
    fakeAsync((async) {
      final runtime = _on();
      final start = DateTime(2026);
      runtime.network.now = () => start.add(async.elapsed);
      final inner = FakeChannel();
      final channel = LogSpyWebSocketChannel(inner, url: _url);
      for (var i = 0; i < 80; i++) {
        channel.sink.add('m$i');
      }
      expect(inner.rawSent, hasLength(80));
      expect(_entry(runtime).messages, hasLength(50));
      async.elapse(const Duration(seconds: 1));
      expect(_entry(runtime).messages.last.data, '(30 messages skipped)');
      channel.sink.add('next');
      expect(_entry(runtime).messages.last.data, 'next');
      expect(_entry(runtime).messages, hasLength(52));
      runtime.store.clear();
    });
  });

  test('keeps at most 500 messages and a bounded number of characters', () {
    final entry = LogSpyWebSocketEntry(id: '1', url: _url, startTime: DateTime(2026));
    for (var i = 0; i < 600; i++) {
      entry
          .addMessage(LogSpyWebSocketMessage(seq: i, sent: true, data: '$i', time: DateTime(2026)));
    }
    expect(entry.messages, hasLength(500));
    expect(entry.messages.first.data, '100');
    for (var i = 0; i < 200; i++) {
      entry.addMessage(
          LogSpyWebSocketMessage(seq: i, sent: true, data: 'x' * 20000, time: DateTime(2026)));
    }
    expect(entry.bodySize, lessThanOrEqualTo(LogSpyWebSocketEntry.maxChars));
  });

  test('nothing is recorded while paused', () {
    final runtime = _on()..paused = true;
    final inner = FakeChannel();
    final channel = LogSpyWebSocketChannel(inner, url: _url);
    channel.sink.add('hidden');
    unawaited(channel.sink.close());
    expect(inner.rawSent, ['hidden']);
    expect(runtime.store.requests, isEmpty);
    expect(runtime.socket.historyLength, 0);
  });

  group('tracking', () {
    LogSpyRuntime onDemand() => LogSpyRuntime.forTest(
          const LogSpyConfig(enabled: true, server: 'srv:1', tracking: LogSpyTracking.onDemand),
          activate: true,
        );

    test('nothing is recorded while it is off, then the open socket shows', () async {
      SharedPreferences.setMockInitialValues({});
      final runtime = onDemand();
      final items = <String>[];
      runtime.recorder.onItem = (type, _, json) => items.add(json);
      // Opened at start, before the saved choice is known.
      final channel = LogSpyWebSocketChannel(FakeChannel(), url: _url);
      channel.sink.add('at start');
      await runtime.loadTracking();
      channel.sink.add('off');
      expect(runtime.store.requests, isEmpty);
      expect(runtime.socket.historyLength, 0);
      expect(runtime.recorder.length, 0);

      runtime.setTracking(true);
      channel.sink.add('on');
      expect(_entry(runtime).messages.map((m) => m.data), ['on']);

      runtime.setTracking(false);
      channel.sink.add('off again');
      unawaited(channel.sink.close());
      expect(_entry(runtime).messages.map((m) => m.data), ['on']);
      expect(items.join(), contains('"data":"on"'));
      expect(items.join(), isNot(contains('off')));
    });

    test('messages from before a saved "on" is known are all sent', () async {
      SharedPreferences.setMockInitialValues({LogSpyRuntime.trackingKey: true});
      final runtime = onDemand();
      final items = <String>[];
      runtime.recorder.onItem = (type, _, json) => items.add(json);
      final channel = LogSpyWebSocketChannel(FakeChannel(), url: _url);
      channel.sink
        ..add('one')
        ..add('two');
      expect(runtime.store.requests, isEmpty);
      await runtime.loadTracking();
      expect(_entry(runtime).messages.map((m) => m.data), ['one', 'two']);
      expect(items, hasLength(2));
      expect(items[0], allOf(contains('"data":"one"'), contains('"lastEventId":"1"')));
      expect(items[1], allOf(contains('"data":"two"'), contains('"lastEventId":"2"')));
    });
  });
}
