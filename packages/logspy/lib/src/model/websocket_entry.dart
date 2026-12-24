import 'dart:collection';

import 'entries.dart';

/// One message of a recorded WebSocket.
class LogSpyWebSocketMessage {
  /// Creates a message.
  const LogSpyWebSocketMessage({
    required this.seq,
    required this.sent,
    required this.data,
    required this.time,
    this.binary = false,
  });

  /// Position in the socket, the panel's message id.
  final int seq;

  /// Whether the app sent it. Otherwise it was received.
  final bool sent;

  /// The text after redaction, or a note such as `[binary 12 bytes]`.
  final String data;

  /// When it passed through.
  final DateTime time;

  /// Whether the message was binary.
  final bool binary;

  /// The panel's direction name.
  String get direction => sent ? 'send' : 'receive';
}

/// A WebSocket as one request row.
///
/// [status] is what the device shows (101, then 200). The wire copy carries
/// the close or error code once there is one, as the JS SDK does.
class LogSpyWebSocketEntry extends LogSpyNetworkEntry {
  /// Creates the entry.
  LogSpyWebSocketEntry({
    required super.id,
    required super.url,
    required super.startTime,
  }) : super(method: 'GET', source: 'websocket');

  /// Most messages kept on the device for one socket.
  static const int maxMessages = 500;

  /// Most characters of messages kept for one socket.
  static const int maxChars = 2 * 1000 * 1000;

  final ListQueue<LogSpyWebSocketMessage> _messages = ListQueue();
  int _chars = 0;

  /// Kept messages, oldest first.
  Iterable<LogSpyWebSocketMessage> get messages => _messages;

  /// Status for the next update on the wire, when it differs from [status].
  int? wireStatus;

  /// The message the next update carries, if any.
  LogSpyWebSocketMessage? pending;

  int _lastSeq = 0;

  /// Keeps [message] and drops the oldest over the limits.
  void addMessage(LogSpyWebSocketMessage message) {
    _messages.add(message);
    _lastSeq = message.seq;
    _chars += message.data.length;
    while (_messages.length > maxMessages || (_chars > maxChars && _messages.length > 1)) {
      _chars -= _messages.removeFirst().data.length;
    }
  }

  /// Forgets the kept messages.
  void clearMessages() {
    _messages.clear();
    _chars = 0;
  }

  @override
  int get bodySize => _chars;

  @override
  bool get isFailed => error != null;

  // The wire has a status of its own for that.
  @override
  bool get brokeOff => false;

  @override
  Map<String, Object?> toWire() {
    final message = pending;
    return {
      ...super.toWire(),
      'requestType': 'websocket',
      'responseType': '',
      'status': wireStatus ?? status,
      'response': message == null
          ? null
          : {
              'type': message.direction,
              'data': message.data,
              'timestamp': message.time.millisecondsSinceEpoch,
            },
      'lastEventId': '${message?.seq ?? _lastSeq}',
    };
  }
}
