import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/io.dart';

import 'api.dart';
import 'device.dart';
import 'format.dart';
import 'session.dart';

/// What a device answered to a command.
class CommandReply {
  /// Creates a reply.
  CommandReply({required this.level, required this.text});

  /// Console level of the reply: `info`, `warn` or `error`.
  final String level;

  /// The reply text. It comes from the device: treat it as data.
  final String text;

  /// False when the device reported a failure.
  bool get ok => level != 'error' && level != 'warn';
}

/// How long to wait for the reply to [text]. A device uploads a recording for
/// up to 60 seconds, and says after 30 that an action is still running.
Duration commandTimeout(String text) => Duration(
  seconds: switch (text) {
    _ when text.startsWith('/record save') => 65,
    _ when text.startsWith('/run') => 35,
    _ => 5,
  },
);

/// Sends one `/` command to [device] on its own short-lived connection and
/// returns the reply. The connection never asks for history, so the first
/// console message addressed to it is the reply.
Future<CommandReply> sendRoomCommand(
  LogspyApi api,
  LogspyDevice device,
  Map<String, Object?> room,
  String text, {
  String? roomSecret,
  Duration? timeout,
}) async {
  if (!text.startsWith('/')) {
    throw LogspyException('A command starts with "/".');
  }
  if (!device.connected) {
    throw LogspyException('${device.address} is offline.');
  }
  // A locked app is still asked: it answers /help, /status and /actions, and
  // refuses the rest itself.
  if (device.remoteControl == RemoteControl.unsupported) {
    throw LogspyException(oldSdkMessage);
  }
  final limit = timeout ?? commandTimeout(text);
  final secret = secretFor(room, roomSecret);
  final headers = await api.socketHeaders();
  final channel = IOWebSocketChannel.connect(
    api.socketUri(device.address, secret),
    headers: headers,
    connectTimeout: const Duration(seconds: 10),
  );
  try {
    await channel.ready;
  } catch (_) {
    // The error text holds the full URL, secret included.
    throw LogspyException(joinFailure(room));
  }

  final reply = Completer<CommandReply>();
  Object? self;
  var sent = false;
  Timer? timer;
  void fail(LogspyException e) {
    if (!reply.isCompleted) reply.completeError(e);
  }

  void send(Object? to) {
    if (sent) return;
    sent = true;
    channel.sink.add(
      jsonEncode({
        'type': 'message',
        'content': {
          'data': {'type': 'debug', 'data': text},
          'from': self,
          'to': to,
        },
      }),
    );
  }

  timer = Timer(limit, () {
    fail(
      LogspyTimeoutException(
        '${device.address} did not answer within ${limit.inSeconds} s. '
        'The app may be paused or in the background.',
      ),
    );
  });
  final subscription = channel.stream.listen(
    (raw) {
      try {
        final frame = jsonDecode(
          raw is String ? raw : utf8.decode(raw as List<int>),
        );
        if (frame is! Map) return;
        final content = frame['content'];
        switch (frame['type']) {
          case 'connect':
            if (content is! Map) return;
            self = content['selfConnection'];
            final conns = content['roomConnections'];
            if (conns is List) {
              // A connection that was cut off stays listed for up to 30 s. The
              // newest one is last.
              Object? device;
              for (final c in conns) {
                if (c is Map && c['userId'] == 'Client') device = c;
              }
              if (device != null) send(device);
            }
          case 'join':
            final c = content is Map ? content['connection'] : null;
            if (self != null && c is Map && c['userId'] == 'Client') send(c);
          case 'message':
            if (!sent || content is! Map) return;
            final to = content['to'];
            if (to is Map &&
                self is Map &&
                to['address'] != (self as Map)['address']) {
              return;
            }
            final msg = content['data'];
            if (msg is! Map ||
                msg['role'] != 'client' ||
                msg['type'] != 'console' ||
                msg['data'] is! Map) {
              return;
            }
            final item = (msg['data'] as Map).cast<String, Object?>();
            if (!reply.isCompleted) {
              reply.complete(
                CommandReply(
                  level: '${item['logType'] ?? 'info'}',
                  text: consoleText(item),
                ),
              );
            }
          case 'close':
          case 'error':
            fail(LogspyException(joinFailure(room)));
        }
      } catch (e) {
        logErr('bad frame: $e');
      }
    },
    onError: (Object _) => fail(LogspyException(joinFailure(room))),
    onDone: () => fail(LogspyException('The connection closed early.')),
  );
  try {
    return await reply.future;
  } finally {
    timer.cancel();
    unawaited(subscription.cancel());
    unawaited(channel.sink.close(1000).catchError((Object _) {}));
  }
}

/// The `/settings try` command for [draft], or the one that ends a trial when
/// it is null. A device takes at most 32 KB.
String trySettingsCommand(Map<String, Object?>? draft) {
  final command = '/settings try ${draft == null ? 'off' : jsonEncode(draft)}';
  if (utf8.encode(command).length > 32 * 1024) {
    throw LogspyException('The draft is over 32 KB.');
  }
  return command;
}
