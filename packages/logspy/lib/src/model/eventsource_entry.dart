import 'dart:collection';

import 'entries.dart';

/// One Server-Sent Event (SSE) message captured on an `EventSource` stream.
class LogSpyEventSourceMessage {
  /// Creates an SSE message.
  const LogSpyEventSourceMessage({
    required this.id,
    required this.data,
    required this.time,
    this.event,
  });

  /// Event id (or sequence number when the server omitted `id:`).
  final String id;

  /// Redacted event data text.
  final String data;

  /// When the event arrived.
  final DateTime time;

  /// Optional SSE event name (`event: ...`).
  final String? event;
}

/// An SSE (`EventSource`) stream represented as one Network tab row matching
/// the panel's `EventsourceTable`.
class LogSpyEventSourceEntry extends LogSpyNetworkEntry {
  /// Creates an SSE entry.
  LogSpyEventSourceEntry({
    required super.id,
    required super.url,
    required super.startTime,
    super.source = 'sse',
    super.requestHeaders,
  }) : super(method: 'GET');

  /// Most messages kept for one stream.
  static const int maxMessages = 500;

  /// Most characters kept across all messages for one stream.
  static const int maxChars = 2 * 1000 * 1000;

  final ListQueue<LogSpyEventSourceMessage> _messages = ListQueue();
  int _chars = 0;

  /// Kept SSE messages, oldest first.
  Iterable<LogSpyEventSourceMessage> get messages => _messages;

  /// Latest message sent on the next wire update.
  LogSpyEventSourceMessage? pending;

  /// Appends [message] and drops oldest entries past memory caps.
  void addMessage(LogSpyEventSourceMessage message) {
    _messages.add(message);
    _chars += message.data.length;
    while (_messages.length > maxMessages || (_chars > maxChars && _messages.length > 1)) {
      _chars -= _messages.removeFirst().data.length;
    }
  }

  @override
  int get bodySize => _chars;

  @override
  bool get isPending => status == 0 && endTime == null && error == null;

  @override
  bool get isFailed => error != null || (status >= 400);

  @override
  String get statusLine {
    if (error != null) return 'Failed';
    if (endTime != null) return status > 0 ? '$status Closed' : 'Closed';
    return isPending ? 'Pending' : 'Open';
  }

  @override
  bool get brokeOff => false;

  @override
  Map<String, Object?> toWire() {
    final msg = pending;
    return {
      ...super.toWire(),
      'requestType': 'eventsource',
      'responseType': '',
      'response': msg == null
          ? null
          : {
              'id': msg.id,
              'data': msg.data,
              'timestamp': msg.time.millisecondsSinceEpoch,
              if (msg.event != null && msg.event!.isNotEmpty) 'event': msg.event,
            },
    };
  }
}
