/// What a [LogspyEvent] carries.
enum LogspyEventKind {
  /// A console line, route steps and errors included.
  console,

  /// A new state of a request.
  network,

  /// System details.
  system,

  /// A storage snapshot.
  storage,

  /// SDK and device facts.
  clientInfo,

  /// The app joined the room.
  online,

  /// The app left the room.
  offline,
}

/// Something a device sent while we were connected.
class LogspyEvent {
  /// Creates an event.
  LogspyEvent(this.kind, this.data, {this.live = false, this.sequence = 0});

  /// The kind of data.
  final LogspyEventKind kind;

  /// The wire payload, as described in the protocol. Empty for
  /// [LogspyEventKind.online] and [LogspyEventKind.offline].
  final Map<String, Object?> data;

  /// True when the device sent it as it happened, false for history.
  final bool live;

  /// Order of live events in this session, starting at 1. 0 for history.
  final int sequence;
}
