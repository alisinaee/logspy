// fake_async comes with flutter_test but is not a direct dependency.
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logspy/src/core/internal_log.dart';
import 'package:logspy/src/protocol/messages.dart';
import 'package:logspy/src/transport/room.dart';
import 'package:logspy/src/transport/room_memory.dart';
import 'package:logspy/src/transport/socket.dart';

import '../support/memory_room_store.dart';
import 'fake_channel.dart';

const Map<String, Object?> _self = {'address': 'self-1', 'userId': 'Client'};
const Map<String, Object?> _panel = {'address': 'dbg-1', 'userId': 'Debugger'};

Map<String, Object?> _connectFrame({List<Map<String, Object?>> peers = const []}) => {
      'type': 'connect',
      'content': {
        'selfConnection': _self,
        'roomConnections': [_self, ...peers]
      },
    };

Map<String, Object?> _panelMessage(String type, Object? data, {Object? to = _self}) => {
      'type': 'message',
      'content': {
        'data': {'type': type, 'data': data},
        'from': _panel,
        'to': to,
      },
    };

class Harness {
  Harness({
    this.roomStatus = 200,
    int historyLimit = 5000,
    this.failChannels = 0,
    MemoryRoomStore? store,
  }) {
    client = MockClient((request) async {
      roomRequests.add(request);
      if (roomStatus != 200) return http.Response('x', roomStatus);
      return http.Response(
          jsonEncode({
            'data': {'address': 'room-1', 'name': 'n'}
          }),
          200);
    });
    socket = LogSpySocket(
      endpoints: LogSpyEndpoints('srv:1', ssl: false),
      project: 'proj',
      title: 'My App',
      diagnostics: diagnostics,
      onRequest: requests.add,
      onDebuggerJoined: () => joined++,
      secret: null,
      memory: store == null ? null : _memory(store),
      onRoomConfirmed: () => confirmed++,
      httpClient: client,
      historyLimit: historyLimit,
      channelFactory: (uri) {
        uris.add(uri);
        if (failChannels > 0 && uris.length <= failChannels) {
          final channel = FakeChannel(failReady: true);
          channels.add(channel);
          return channel;
        }
        final channel = FakeChannel();
        channels.add(channel);
        return channel;
      },
    );
    socket.state.addListener(() => states.add(socket.state.value));
  }

  final int roomStatus;
  final int failChannels;
  final diagnostics = LogSpyDiagnostics();
  final roomRequests = <http.Request>[];
  final uris = <Uri>[];
  final channels = <FakeChannel>[];
  final requests = <LogSpyPanelRequest>[];
  final states = <LogSpyConnection>[];
  int joined = 0;
  int confirmed = 0;
  late final http.Client client;
  late final LogSpySocket socket;

  FakeChannel get channel => channels.last;
}

LogSpyRoomMemory _memory(MemoryRoomStore store) =>
    LogSpyRoomMemory(store: store, server: 'http://srv:1', locked: false);

// A store that holds the room of the last run.
MemoryRoomStore _lastRun(FakeAsync async) {
  final store = MemoryRoomStore();
  _memory(store).save('old-room');
  async.flushMicrotasks();
  return store;
}

Map<String, Object?> _msg(String type, String id) => makeMessage(type, {'id': id, 'n': id});

/// Runs [body] with fake time and flushes microtasks.
void _timed(String name, void Function(FakeAsync async) body) {
  test(name, () => fakeAsync(body));
}

void main() {
  group('connecting', () {
    _timed('goes connecting then online and joins the room', (async) {
      final h = Harness();
      expect(h.socket.state.value, LogSpyConnection.off);
      h.socket.start('ios/17 logspy/1');
      expect(h.socket.state.value, LogSpyConnection.connecting);
      async.flushMicrotasks();
      expect(h.states, [LogSpyConnection.connecting, LogSpyConnection.online]);
      expect(h.socket.room!.address, 'room-1');
      expect(h.roomRequests.single.url.queryParameters['name'], 'ios/17 logspy/1');
      expect(h.roomRequests.single.url.queryParameters['group'], 'proj');
      expect(h.uris.single.path, '/api/v1/ws/room/join');
      expect(h.uris.single.queryParameters['address'], 'room-1');
      final info = h.channel.sentOf('updateRoomInfo').single;
      final inner = ((info['content']! as Map)['info']! as Map);
      expect(inner['name'], 'ios/17 logspy/1');
      expect(inner['group'], 'proj');
      expect((inner['tags']! as Map)['title'], 'My App');
      h.socket.stop();
    });

    _timed('start twice connects once', (async) {
      final h = Harness();
      h.socket.start('a');
      h.socket.start('b');
      async.flushMicrotasks();
      expect(h.roomRequests, hasLength(1));
      expect(h.channels, hasLength(1));
      h.socket.stop();
    });

    _timed('a failing room create goes offline and retries', (async) {
      final h = Harness(roomStatus: 500);
      h.socket.start('a');
      async.flushMicrotasks();
      expect(h.socket.state.value, LogSpyConnection.offline);
      expect(h.diagnostics.items.last.message, contains('Could not connect'));
      expect(h.socket.room, isNull);
      async.elapse(const Duration(seconds: 2));
      async.flushMicrotasks();
      expect(h.roomRequests, hasLength(2));
      h.socket.stop();
    });

    _timed('a channel that never gets ready times out after 10 s', (async) {
      final h = Harness();
      var made = 0;
      final socket = LogSpySocket(
        endpoints: LogSpyEndpoints('srv:1', ssl: false),
        project: 'p',
        title: 't',
        diagnostics: h.diagnostics,
        onRequest: (_) {},
        onDebuggerJoined: () {},
        httpClient: h.client,
        channelFactory: (_) {
          made++;
          return FakeChannel(neverReady: true);
        },
      );
      socket.start('a');
      async.flushMicrotasks();
      expect(socket.state.value, LogSpyConnection.connecting);
      async.elapse(const Duration(seconds: 10));
      async.flushMicrotasks();
      expect(socket.state.value, LogSpyConnection.offline);
      expect(made, 1);
      socket.stop();
    });

    _timed('rename sends room info when online', (async) {
      final h = Harness();
      h.socket.start('old');
      async.flushMicrotasks();
      h.socket.rename('new');
      final infos = h.channel.sentOf('updateRoomInfo');
      expect(infos, hasLength(2));
      expect((((infos.last['content']! as Map)['info']! as Map))['name'], 'new');
      h.socket.stop();
    });
  });

  group('the room of the last run', () {
    _timed('is joined without creating one, and shows after connect', (async) {
      final h = Harness(store: _lastRun(async));
      h.socket.start('d');
      async.flushMicrotasks();
      expect(h.roomRequests, isEmpty);
      expect(h.uris.single.queryParameters['address'], 'old-room');
      expect(h.socket.state.value, LogSpyConnection.online);
      expect(h.socket.room, isNull);
      h.channel.serverSend(_connectFrame());
      async.flushMicrotasks();
      expect(h.socket.room!.address, 'old-room');
      expect(h.confirmed, 1);
      h.socket.stop();
    });

    _timed('is replaced when the server ends the socket before connect', (async) {
      final ends = <void Function(Harness)>[
        (h) => h.channel.serverSend({'type': 'error', 'content': null}),
        (h) => h.channel.serverSend({'type': 'close', 'content': null}),
        (h) => h.channel.serverClose(),
        (h) => async.elapse(const Duration(seconds: 10)), // no pong
      ];
      for (final end in ends) {
        final store = _lastRun(async);
        final h = Harness(store: store);
        h.socket.start('d');
        async.flushMicrotasks();
        end(h);
        async.flushMicrotasks();
        expect(h.socket.state.value, LogSpyConnection.offline);
        expect(h.socket.room, isNull);
        expect(store.text, '');
        async.elapse(const Duration(seconds: 2));
        async.flushMicrotasks();
        expect(h.roomRequests, hasLength(1));
        expect(h.uris.last.queryParameters['address'], 'room-1');
        expect(h.socket.room!.address, 'room-1');
        expect(store.text, contains('"address":"room-1"'));
        h.socket.stop();
      }
    });

    _timed('is kept while the server cannot be reached', (async) {
      final store = _lastRun(async);
      final h = Harness(store: store, failChannels: 1);
      h.socket.start('d');
      async.flushMicrotasks();
      expect(h.socket.state.value, LogSpyConnection.offline);
      expect(h.socket.room, isNull);
      async.elapse(const Duration(seconds: 2));
      async.flushMicrotasks();
      expect([for (final u in h.uris) u.queryParameters['address']], ['old-room', 'old-room']);
      expect(h.roomRequests, isEmpty);
      expect(store.text, contains('old-room'));
      h.socket.stop();
    });

    _timed('is kept when the server closes it after connect', (async) {
      final h = Harness(store: _lastRun(async));
      h.socket.start('d');
      async.flushMicrotasks();
      h.channel.serverSend(_connectFrame());
      h.channel.serverSend({'type': 'close', 'content': null});
      async.flushMicrotasks();
      expect(h.socket.room!.address, 'old-room');
      async.elapse(const Duration(seconds: 2));
      async.flushMicrotasks();
      expect(h.uris.last.queryParameters['address'], 'old-room');
      expect(h.roomRequests, isEmpty);
      h.socket.stop();
    });

    _timed('a new room is saved for the next run', (async) {
      final store = MemoryRoomStore();
      final h = Harness(store: store);
      h.socket.start('d');
      async.flushMicrotasks();
      expect(h.socket.room!.address, 'room-1');
      expect(store.text, contains('"address":"room-1"'));
      h.socket.stop();
    });

    _timed('a store that never answers delays connecting by 1 s', (async) {
      final h = Harness(store: MemoryRoomStore(hangs: true));
      h.socket.start('d');
      async.elapse(const Duration(seconds: 1));
      async.flushMicrotasks();
      expect(h.socket.state.value, LogSpyConnection.online);
      expect(h.roomRequests, hasLength(1));
      h.socket.stop();
    });

    _timed('stop while asking leaves it for the next start', (async) {
      final h = Harness(store: _lastRun(async));
      h.socket.start('d');
      h.socket.stop();
      async.flushMicrotasks();
      expect(h.channels, isEmpty);
      h.socket.start('d');
      async.flushMicrotasks();
      expect(h.uris.single.queryParameters['address'], 'old-room');
      h.socket.stop();
    });
  });

  group('history and flush', () {
    _timed('broadcasts before connect are kept and flushed on debugger-online', (async) {
      final h = Harness();
      h.socket.broadcast(_msg('console', 'a'));
      h.socket.broadcast(_msg('console', 'b'));
      expect(h.socket.historyLength, 2);
      h.socket.start('d');
      async.flushMicrotasks();
      // Online, but nothing is pushed until a debugger asks.
      expect(h.channel.sentOf('broadcast'), isEmpty);
      expect(h.channel.sentOf('message'), isEmpty);

      h.channel.serverSend(_connectFrame(peers: [_panel]));
      h.channel.serverSend(_panelMessage('debugger-online', {'latestId': null}));
      async.flushMicrotasks();
      final flushed = h.channel.sentOf('message');
      expect(flushed, hasLength(2));
      final ids = [
        for (final f in flushed) ((((f['content']! as Map)['data']! as Map)['data']! as Map)['id']),
      ];
      expect(ids, ['a', 'b']);
      final first = flushed.first['content']! as Map;
      expect(first['from'], _self);
      expect(first['to'], _panel);
      expect(h.requests.single.type, 'debugger-online');
      expect(h.requests.single.from, _panel);
      h.socket.stop();
    });

    _timed('latestId resends from its first frame', (async) {
      final h = Harness();
      for (final id in ['a', 'b', 'c', 'd']) {
        h.socket.broadcast(_msg('console', id));
      }
      h.socket.start('d');
      async.flushMicrotasks();
      h.channel.serverSend(_connectFrame(peers: [_panel]));
      h.channel.serverSend(_panelMessage('debugger-online', {'latestId': 'b'}));
      async.flushMicrotasks();
      final ids = [
        for (final f in h.channel.sentOf('message'))
          ((((f['content']! as Map)['data']! as Map)['data']! as Map)['id']),
      ];
      expect(ids, ['b', 'c', 'd']);
      h.socket.stop();
    });

    _timed('a request updated after latestId is resent from its first frame', (async) {
      final h = Harness();
      for (final id in ['a', 'r', 'b', 'r']) {
        h.socket.broadcast(_msg('network', id));
      }
      h.socket.start('d');
      async.flushMicrotasks();
      h.channel.serverSend(_connectFrame(peers: [_panel]));
      h.channel.serverSend(_panelMessage('debugger-online', {'latestId': 'r'}));
      async.flushMicrotasks();
      final ids = [
        for (final f in h.channel.sentOf('message'))
          ((((f['content']! as Map)['data']! as Map)['data']! as Map)['id']),
      ];
      expect(ids, ['r', 'b', 'r']);
      h.socket.stop();
    });

    _timed('an unknown latestId flushes everything', (async) {
      final h = Harness();
      h.socket.broadcast(_msg('console', 'a'));
      h.socket.start('d');
      async.flushMicrotasks();
      h.channel.serverSend(_connectFrame());
      h.channel.serverSend(_panelMessage('debugger-online', {'latestId': 'zzz'}));
      async.flushMicrotasks();
      expect(h.channel.sentOf('message'), hasLength(1));
      h.socket.stop();
    });

    _timed('keep false messages are sent live but not kept', (async) {
      final h = Harness();
      h.socket.broadcast(_msg('client-info', 'x'), keep: false);
      expect(h.socket.historyLength, 0);
      h.socket.start('d');
      async.flushMicrotasks();
      h.socket.broadcast(_msg('client-info', 'y'), keep: false);
      expect(h.socket.historyLength, 0);
      expect(h.channel.sentOf('broadcast'), hasLength(1));
      h.socket.stop();
    });

    _timed('online broadcasts go out at once and are also kept', (async) {
      final h = Harness();
      h.socket.start('d');
      async.flushMicrotasks();
      h.socket.broadcast(_msg('console', 'live'));
      final sent = h.channel.sentOf('broadcast');
      expect(sent, hasLength(1));
      expect((((sent.single['content']! as Map)['data']! as Map)['type']), 'console');
      expect(h.socket.historyLength, 1);
      h.socket.stop();
    });

    _timed('history is capped at historyLimit, dropping the oldest', (async) {
      final h = Harness(historyLimit: 3);
      for (var i = 0; i < 5; i++) {
        h.socket.broadcast(_msg('console', 'm$i'));
      }
      expect(h.socket.historyLength, 3);
      h.socket.start('d');
      async.flushMicrotasks();
      h.channel.serverSend(_connectFrame());
      h.channel.serverSend(_panelMessage('debugger-online', null));
      async.flushMicrotasks();
      final ids = [
        for (final f in h.channel.sentOf('message'))
          ((((f['content']! as Map)['data']! as Map)['data']! as Map)['id']),
      ];
      expect(ids, ['m2', 'm3', 'm4']);
      h.socket.stop();
    });

    _timed('messages that cannot be encoded are sent with toString', (async) {
      final h = Harness();
      h.socket.start('d');
      async.flushMicrotasks();
      h.socket.broadcast({
        'type': 'x',
        'data': {'when': DateTime.utc(2020), 'o': Object()}
      });
      final data = (((h.channel.sentOf('broadcast').single['content']! as Map)['data']!
          as Map)['data']! as Map);
      expect(data['when'], '2020-01-01 00:00:00.000Z');
      expect(data['o'], "Instance of 'Object'");
      h.socket.stop();
    });
  });

  group('frames from the server', () {
    _timed('connect with a Debugger already in the room joins it', (async) {
      final h = Harness();
      h.socket.start('d');
      async.flushMicrotasks();
      expect(h.socket.hasDebugger, isFalse);
      h.channel.serverSend(_connectFrame(peers: [_panel]));
      async.flushMicrotasks();
      expect(h.joined, 1);
      expect(h.socket.hasDebugger, isTrue);
      h.socket.stop();
    });

    _timed('connect without a Debugger does not call onDebuggerJoined', (async) {
      final h = Harness();
      h.socket.start('d');
      async.flushMicrotasks();
      h.channel.serverSend(_connectFrame(peers: [
        {'address': 'other', 'userId': 'Client'},
      ]));
      async.flushMicrotasks();
      expect(h.joined, 0);
      expect(h.socket.hasDebugger, isFalse);
      h.socket.stop();
    });

    _timed('join and leave of a Debugger toggle hasDebugger', (async) {
      final h = Harness();
      h.socket.start('d');
      async.flushMicrotasks();
      h.channel.serverSend(_connectFrame());
      h.channel.serverSend({
        'type': 'join',
        'content': {'connection': _panel}
      });
      async.flushMicrotasks();
      expect(h.joined, 1);
      expect(h.socket.hasDebugger, isTrue);
      h.channel.serverSend({
        'type': 'join',
        'content': {
          'connection': {'address': 'c2', 'userId': 'Client'}
        }
      });
      async.flushMicrotasks();
      expect(h.joined, 1);
      h.channel.serverSend({
        'type': 'leave',
        'content': {'connection': _panel}
      });
      async.flushMicrotasks();
      expect(h.socket.hasDebugger, isFalse);
      h.socket.stop();
    });

    _timed('interactive requests reach onRequest with from', (async) {
      final h = Harness();
      h.socket.start('d');
      async.flushMicrotasks();
      h.channel.serverSend(_connectFrame(peers: [_panel]));
      h.channel.serverSend(_panelMessage('refresh', 'system'));
      h.channel.serverSend(_panelMessage('atom-detail', 'abc'));
      h.channel.serverSend(_panelMessage('atom-detail-xyz', null));
      async.flushMicrotasks();
      expect([for (final r in h.requests) r.type], ['refresh', 'atom-detail', 'atom-detail-xyz']);
      expect(h.requests.first.data, 'system');
      expect(h.requests.first.from, _panel);
      h.socket.stop();
    });

    _timed('unicast messages for another connection are ignored', (async) {
      final h = Harness();
      h.socket.start('d');
      async.flushMicrotasks();
      h.channel.serverSend(_connectFrame(peers: [_panel]));
      h.channel.serverSend(_panelMessage('refresh', 'system', to: {'address': 'someone-else'}));
      async.flushMicrotasks();
      expect(h.requests, isEmpty);
      h.socket.stop();
    });

    _timed('non interactive types, bad shapes and bad json are ignored', (async) {
      final h = Harness();
      h.socket.start('d');
      async.flushMicrotasks();
      h.channel.serverSend(_connectFrame(peers: [_panel]));
      h.channel.serverSend(_panelMessage('console', null));
      h.channel.serverSend({'type': 'message', 'content': 'nope'});
      h.channel.serverSend({
        'type': 'message',
        'content': {'data': 'nope', 'to': _self}
      });
      h.channel.serverSend({
        'type': 'message',
        'content': {
          'data': {'type': 5},
          'to': _self
        }
      });
      h.channel.serverSendRaw('not json {');
      h.channel.serverSendRaw('[1,2]');
      h.channel.serverSendRaw(42);
      h.channel.serverSend({'type': 'unknown', 'content': null});
      async.flushMicrotasks();
      expect(h.requests, isEmpty);
      expect(h.socket.state.value, LogSpyConnection.online);
      h.socket.stop();
    });

    _timed('messages before the connect frame are ignored (no self yet)', (async) {
      final h = Harness();
      h.socket.start('d');
      async.flushMicrotasks();
      h.channel.serverSend(_panelMessage('refresh', 'system'));
      async.flushMicrotasks();
      expect(h.requests, isEmpty);
      h.socket.stop();
    });

    _timed('reply addresses the given connection and defaults to the debugger', (async) {
      final h = Harness();
      h.socket.start('d');
      async.flushMicrotasks();
      h.channel.serverSend(_connectFrame(peers: [_panel]));
      async.flushMicrotasks();
      final msg = makeMessage('system', {'a': 1});
      h.socket.reply(msg, {'address': 'dbg-2'});
      h.socket.reply(msg, null);
      final sent = h.channel.sentOf('message');
      expect((sent[0]['content']! as Map)['to'], {'address': 'dbg-2'});
      expect((sent[1]['content']! as Map)['to'], _panel);
      expect((sent[1]['content']! as Map)['from'], _self);
      h.socket.stop();
    });

    _timed('reply does nothing while not online', (async) {
      final h = Harness();
      h.socket.reply(makeMessage('system', {}), _panel);
      h.socket.start('d');
      async.flushMicrotasks();
      h.socket.stop();
      h.socket.reply(makeMessage('system', {}), _panel);
      expect(h.channel.sentOf('message'), isEmpty);
    });
  });

  group('heartbeat and retry', () {
    _timed('sends a ping every 5 s and stays online while pongs arrive', (async) {
      final h = Harness();
      h.socket.start('d');
      async.flushMicrotasks();
      expect(h.channel.sentOf('ping'), isEmpty);
      async.elapse(const Duration(seconds: 5));
      expect(h.channel.sentOf('ping'), hasLength(1));
      h.channel.serverSend({'type': 'pong'});
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 4));
      expect(h.socket.state.value, LogSpyConnection.online);
      expect(h.channel.sentOf('ping'), hasLength(1));
      async.elapse(const Duration(seconds: 1));
      expect(h.channel.sentOf('ping'), hasLength(2));
      h.socket.stop();
    });

    _timed('a missing pong goes offline and reconnects after 2 s', (async) {
      final h = Harness();
      h.socket.start('d');
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 5)); // ping
      async.elapse(const Duration(seconds: 5)); // no pong
      expect(h.socket.state.value, LogSpyConnection.offline);
      expect(h.diagnostics.items.last.message, contains('No answer from the server'));
      expect(h.channels.first.closed, isTrue);
      expect(h.socket.hasDebugger, isFalse);
      async.elapse(const Duration(milliseconds: 1999));
      async.flushMicrotasks();
      expect(h.channels, hasLength(1));
      async.elapse(const Duration(milliseconds: 1));
      async.flushMicrotasks();
      expect(h.channels, hasLength(2));
      expect(h.socket.state.value, LogSpyConnection.online);
      // The room is reused, not created again.
      expect(h.roomRequests, hasLength(1));
      h.socket.stop();
    });

    _timed('retry waits grow by 1.5x up to 30 s', (async) {
      final h = Harness(failChannels: 100);
      h.socket.start('d');
      async.flushMicrotasks();
      var attempts = h.uris.length;
      expect(attempts, 1);
      final waits = <int>[];
      for (var i = 0; i < 10; i++) {
        var waited = 0;
        while (h.uris.length == attempts && waited < 40000) {
          async.elapse(const Duration(milliseconds: 100));
          waited += 100;
        }
        waits.add(waited);
        attempts = h.uris.length;
      }
      expect(waits.take(4), [2000, 3000, 4500, 6800]);
      expect(waits.last, 30000);
      expect(waits.every((w) => w <= 30000), isTrue);
      h.socket.stop();
    });

    _timed('a successful connect resets the backoff', (async) {
      final h = Harness(failChannels: 2);
      h.socket.start('d');
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 2));
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 3));
      async.flushMicrotasks();
      expect(h.socket.state.value, LogSpyConnection.online);
      // Drop the link: the first wait is 2 s again.
      h.channel.serverClose();
      async.flushMicrotasks();
      expect(h.socket.state.value, LogSpyConnection.offline);
      final before = h.uris.length;
      async.elapse(const Duration(seconds: 2));
      async.flushMicrotasks();
      expect(h.uris.length, before + 1);
      h.socket.stop();
    });

    _timed('the server closing the stream goes offline', (async) {
      final h = Harness();
      h.socket.start('d');
      async.flushMicrotasks();
      h.channel.serverClose();
      async.flushMicrotasks();
      expect(h.socket.state.value, LogSpyConnection.offline);
      expect(h.diagnostics.items.last.message, contains('closed by the server'));
      h.socket.stop();
    });

    _timed('a stream error goes offline', (async) {
      final h = Harness();
      h.socket.start('d');
      async.flushMicrotasks();
      h.channel.serverError(StateError('boom'));
      async.flushMicrotasks();
      expect(h.socket.state.value, LogSpyConnection.offline);
      expect(h.diagnostics.items.last.message, contains('Socket error'));
      h.socket.stop();
    });

    _timed('close and error frames go offline', (async) {
      for (final type in ['close', 'error']) {
        final h = Harness();
        h.socket.start('d');
        async.flushMicrotasks();
        h.channel.serverSend({'type': type, 'content': null});
        async.flushMicrotasks();
        expect(h.socket.state.value, LogSpyConnection.offline, reason: type);
        h.socket.stop();
      }
    });

    _timed('retryNow reconnects at once and only when offline', (async) {
      final h = Harness();
      h.socket.start('d');
      async.flushMicrotasks();
      h.socket.retryNow();
      async.flushMicrotasks();
      expect(h.channels, hasLength(1)); // online: nothing happens
      h.channel.serverClose();
      async.flushMicrotasks();
      expect(h.socket.state.value, LogSpyConnection.offline);
      h.socket.retryNow();
      async.flushMicrotasks();
      expect(h.channels, hasLength(2));
      expect(h.socket.state.value, LogSpyConnection.online);
      h.socket.stop();
    });

    _timed('the old channel is closed when a new one opens', (async) {
      final h = Harness();
      h.socket.start('d');
      async.flushMicrotasks();
      final old = h.channel;
      old.serverClose();
      async.flushMicrotasks();
      h.socket.retryNow();
      async.flushMicrotasks();
      expect(h.channels, hasLength(2));
      expect(old.closed, isTrue);
      async.flushMicrotasks();
      expect(h.socket.state.value, LogSpyConnection.online);
      h.socket.stop();
    });
  });

  group('stop', () {
    _timed('stop closes the channel, goes off and stops retrying', (async) {
      final h = Harness();
      h.socket.start('d');
      async.flushMicrotasks();
      h.socket.stop();
      expect(h.socket.state.value, LogSpyConnection.off);
      expect(h.channel.closed, isTrue);
      async.elapse(const Duration(minutes: 5));
      async.flushMicrotasks();
      expect(h.channels, hasLength(1));
      expect(h.socket.state.value, LogSpyConnection.off);
    });

    _timed('stop while offline cancels the pending retry', (async) {
      final h = Harness();
      h.socket.start('d');
      async.flushMicrotasks();
      h.channel.serverClose();
      async.flushMicrotasks();
      expect(h.socket.state.value, LogSpyConnection.offline);
      h.socket.stop();
      async.elapse(const Duration(minutes: 1));
      async.flushMicrotasks();
      expect(h.channels, hasLength(1));
      expect(h.socket.state.value, LogSpyConnection.off);
    });

    _timed('stop while connecting abandons the attempt', (async) {
      final h = Harness();
      h.socket.start('d');
      h.socket.stop();
      async.flushMicrotasks();
      expect(h.channels, isEmpty);
      expect(h.socket.state.value, LogSpyConnection.off);
    });

    _timed('after stop a late server frame does nothing and start works again', (async) {
      final h = Harness();
      h.socket.start('d');
      async.flushMicrotasks();
      final first = h.channel;
      h.socket.stop();
      first.serverSend(_connectFrame(peers: [_panel]));
      async.flushMicrotasks();
      expect(h.joined, 0);
      h.socket.start('d');
      async.flushMicrotasks();
      expect(h.channels, hasLength(2));
      expect(h.socket.state.value, LogSpyConnection.online);
      h.socket.stop();
    });

    _timed('stop then retryNow stays off', (async) {
      final h = Harness();
      h.socket.start('d');
      async.flushMicrotasks();
      h.socket.stop();
      h.socket.retryNow();
      async.flushMicrotasks();
      expect(h.socket.state.value, LogSpyConnection.off);
    });
  });
}
