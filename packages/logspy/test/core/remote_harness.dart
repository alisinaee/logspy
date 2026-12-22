// A runtime with a fake server and one or two panels, for remote control tests.
// ignore_for_file: public_member_api_docs
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';

import '../transport/fake_channel.dart';

const LogSpyConfig remoteConfig =
    LogSpyConfig(enabled: true, server: 'srv:1', project: 'proj', title: 'T', ssl: false);

const Map<String, Object?> self = {'address': 'self-1', 'userId': 'Client'};
const Map<String, Object?> panel = {'address': 'dbg-1', 'userId': 'Debugger'};
const Map<String, Object?> otherPanel = {'address': 'dbg-2', 'userId': 'Debugger'};

/// One console reply or line: its level and text.
typedef Line = ({String type, String text, Object? to});

class Remote {
  Remote({LogSpyConfig config = remoteConfig, bool activate = true}) {
    runtime = LogSpyRuntime.forTest(
      config,
      activate: activate,
      httpClient: MockClient((_) async => http.Response(
          jsonEncode({
            'data': {'address': 'room-1', 'name': 'n'}
          }),
          200)),
      channelFactory: (_) => channel = FakeChannel(),
    );
  }

  late final LogSpyRuntime runtime;
  late FakeChannel channel;

  /// Call, then let microtasks run.
  void connect() => runtime.socket.start('device');

  void send(String type, Object? data, {Object? from = panel}) => channel.serverSend({
        'type': 'message',
        'content': {
          'data': {'type': type, 'data': data},
          'from': from,
          'to': self,
        },
      });

  /// The `connect` frame, which tells the socket its own address.
  void join() => channel.serverSend({
        'type': 'connect',
        'content': {
          'selfConnection': self,
          'roomConnections': [self],
        },
      });

  void command(String text, {Object? from = panel}) => send('debug', text, from: from);

  Iterable<Map<Object?, Object?>> _messages(String frameType) => [
        for (final frame in channel.sentOf(frameType))
          (frame['content']! as Map)['data'] as Map<Object?, Object?>,
      ];

  /// Messages sent to one panel.
  List<Map<String, Object?>> get unicast => channel.sentOf('message');

  /// Console messages sent to one panel.
  List<Line> get replies => [
        for (final frame in unicast)
          if (((frame['content']! as Map)['data']! as Map)['type'] == 'console')
            _line((frame['content']! as Map)['data']! as Map, (frame['content']! as Map)['to']),
      ];

  List<String> get replyTexts => [for (final r in replies) r.text];

  /// Messages sent to every panel.
  List<Map<Object?, Object?>> get broadcasts => _messages('broadcast').toList();

  List<String> get broadcastTexts => [
        for (final m in broadcasts)
          if (m['type'] == 'console') _line(m, null).text,
      ];

  static Line _line(Map<Object?, Object?> message, Object? to) {
    final data = message['data']! as Map;
    final logs = data['logs']! as List;
    return (
      type: data['logType']! as String,
      text: logs.map((a) => (a as Map)['value']).join(' '),
      to: to,
    );
  }

  /// The tags of every room info sent.
  List<Map<String, Object?>> get tagsSent => [
        for (final frame in channel.sentOf('updateRoomInfo'))
          (((frame['content']! as Map)['info']! as Map)['tags']! as Map).cast<String, Object?>(),
      ];

  Map<String, Object?> get tags => tagsSent.last;
}
