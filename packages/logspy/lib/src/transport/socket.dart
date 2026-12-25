import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../core/internal_log.dart';
import '../protocol/messages.dart';
import 'room.dart';
import 'room_memory.dart';

/// Where the connection to the server stands.
enum LogSpyConnection {
  /// LOGSPY is off or has not started.
  off,

  /// Creating the room or opening the socket.
  connecting,

  /// Joined the room; messages flow.
  online,

  /// Lost the connection; retrying.
  offline,
}

/// A panel request the device should answer.
class LogSpyPanelRequest {
  /// Creates a request.
  const LogSpyPanelRequest(this.type, this.data, this.from);

  /// Request type, such as `refresh` or `atom-detail`.
  final String type;

  /// Request payload.
  final Object? data;

  /// The panel connection that asked; replies go back to it.
  final Object? from;
}

/// Opens a WebSocket. Replaceable in tests.
typedef LogSpyChannelFactory = WebSocketChannel Function(Uri uri);

/// The device side of the LOGSPY socket protocol: room, join, heartbeat,
/// retry, and a message history the panel can ask for again.
///
/// Every failure stays inside this class. Nothing here throws to callers.
class LogSpySocket {
  /// Creates a socket. Call [start] to connect.
  LogSpySocket({
    required this.endpoints,
    required this.project,
    required String title,
    required this.diagnostics,
    required this.onRequest,
    required this.onDebuggerJoined,
    this.secret,
    http.Client? httpClient,
    LogSpyChannelFactory? channelFactory,
    this.historyLimit = 5000,
    this.extraTags,
    this.memory,
    this.onRoomConfirmed,
    this.beforeJoin,
  })  : _title = title,
        _http = httpClient ?? http.Client(),
        _channelFactory = channelFactory ?? WebSocketChannel.connect;

  /// Heartbeat interval and pong timeout, as in the JS SDK.
  static const Duration heartbeat = Duration(seconds: 5);

  /// First retry wait. Each retry waits 1.5 times longer, up to [maxRetry].
  static const Duration firstRetry = Duration(seconds: 2);

  /// Longest wait between retries.
  static const Duration maxRetry = Duration(seconds: 30);

  /// Server addresses.
  final LogSpyEndpoints endpoints;

  /// Room tags besides `title`, `name` and `group`, read each time the room
  /// info is sent.
  final Map<String, String> Function()? extraTags;

  /// Keeps the room for the next run of the app. Null to always make one.
  final LogSpyRoomMemory? memory;

  /// Called when the server has accepted the room of the last run, which
  /// [room] does not show before.
  final VoidCallback? onRoomConfirmed;

  /// Done on every connect before the room is joined, so before anything is
  /// sent. A failure does not stop the connection.
  final Future<void> Function()? beforeJoin;

  /// Project, shown as the room group.
  final String project;

  /// Room label.
  String get title => _title;
  String _title;

  /// Room secret.
  final String? secret;

  /// Where LOGSPY's own problems go.
  final LogSpyDiagnostics diagnostics;

  /// Called for each panel request addressed to this device.
  final void Function(LogSpyPanelRequest request) onRequest;

  /// Called when a panel joins the room, to send `client-info`.
  final VoidCallback onDebuggerJoined;

  /// Most broadcast messages kept for the panel's `debugger-online` flush.
  /// Large messages also count against a size budget, so fewer may be kept.
  final int historyLimit;

  // Approximate, in characters of the strings the kept messages hold.
  static const int _historyBudget = 24 * 1024 * 1024;

  final http.Client _http;
  final LogSpyChannelFactory _channelFactory;

  /// Connection state for the UI.
  final ValueNotifier<LogSpyConnection> state = ValueNotifier(LogSpyConnection.off);

  /// The joined room, once created. The room of the last run shows only after
  /// the server accepts it, so no link leads to a refused room.
  LogSpyRoom? get room => _unconfirmed ? null : _room;

  /// Whether a panel is in the room right now.
  bool get hasDebugger => _debugger != null;

  String _deviceName = '';
  LogSpyRoom? _room;
  // The room of the last run, until the server's `connect` frame.
  bool _unconfirmed = false;
  Future<String?>? _recall;
  bool _askedMemory = false;
  WebSocketChannel? _channel;
  StreamSubscription<Object?>? _subscription;
  Object? _self;
  Object? _debugger;
  Timer? _pingTimer;
  Timer? _pongTimer;
  Timer? _retryTimer;
  Duration _retryWait = firstRetry;
  bool _stopped = true;
  int _generation = 0;

  final ListQueue<(Map<String, Object?>, int)> _history = ListQueue();
  int _historySize = 0;

  /// Connects with [deviceName] as the room name. Safe to call again.
  void start(String deviceName) {
    _deviceName = deviceName;
    if (!_stopped) return;
    _stopped = false;
    unawaited(_connect());
  }

  /// Closes the socket and stops retrying.
  void stop() {
    _stopped = true;
    _generation++;
    _clearTimers();
    _closeChannel();
    state.value = LogSpyConnection.off;
  }

  /// Retry now if offline, for example when the app returns to the
  /// foreground.
  void retryNow() {
    if (_stopped) return;
    if (state.value == LogSpyConnection.offline) {
      _retryTimer?.cancel();
      _retryWait = firstRetry;
      unawaited(_connect());
    }
  }

  /// Changes the room title shown in the panel's device list.
  void retitle(String title) {
    if (title == _title) return;
    _title = title;
    if (state.value == LogSpyConnection.online) _sendRoomInfo();
  }

  /// Updates the device name, for example once device details are known.
  void rename(String deviceName) {
    _deviceName = deviceName;
    if (state.value == LogSpyConnection.online) _sendRoomInfo();
  }

  /// Sends [message] to every peer and keeps it for later flushes.
  ///
  /// With [keep] false the message is not kept for flushes; use it for
  /// messages the panel asks for again anyway, such as `client-info`.
  void broadcast(Map<String, Object?> message, {bool keep = true}) {
    final frame = broadcastFrame(message);
    if (keep) {
      final size = _sizeOf(frame);
      _history.add((frame, size));
      _historySize += size;
      while (_history.length > historyLimit ||
          (_historySize > _historyBudget && _history.length > 1)) {
        _historySize -= _history.removeFirst().$2;
      }
    }
    if (state.value == LogSpyConnection.online) _send(frame);
  }

  /// Replaces every kept message with what [change] makes of it.
  void rewrite(Object? Function(Object? message) change) {
    final kept = [
      for (final (frame, _) in _history) change(frame)! as Map<String, Object?>,
    ];
    _history.clear();
    _historySize = 0;
    for (final frame in kept) {
      final size = _sizeOf(frame);
      _history.add((frame, size));
      _historySize += size;
    }
  }

  // Rough size of a message: string lengths, a few units for anything else.
  static int _sizeOf(Object? value) {
    if (value is String) return value.length;
    var size = 8;
    if (value is Map) {
      for (final item in value.values) {
        size += _sizeOf(item);
      }
    } else if (value is Iterable) {
      for (final item in value) {
        size += _sizeOf(item);
      }
    }
    return size;
  }

  /// Sends [message] to one panel connection.
  void reply(Map<String, Object?> message, Object? to) {
    if (state.value != LogSpyConnection.online) return;
    _send(unicastFrame(message, _self, to ?? _debugger));
  }

  Future<void> _connect() async {
    final generation = ++_generation;
    _clearTimers();
    _closeChannel();
    state.value = LogSpyConnection.connecting;
    try {
      // Beside finding the room, so it costs no time of its own.
      final ready = beforeJoin?.call().catchError((Object _) {});
      if (_room == null) {
        await _findRoom(generation);
        if (generation != _generation) return;
      }
      if (ready != null) await ready;
      if (generation != _generation) return;
      final channel = _channelFactory(endpoints.joinRoom(_room!.address, secret: secret));
      _channel = channel;
      await channel.ready.timeout(const Duration(seconds: 10));
      if (generation != _generation) {
        unawaited(channel.sink.close());
        return;
      }
      _subscription = channel.stream.listen(
        (data) => _onFrame(data, generation),
        onError: (Object error) => _offline(generation, 'Socket error: $error'),
        onDone: () => _offline(generation, 'Socket closed by the server'),
        cancelOnError: true,
      );
      _retryWait = firstRetry;
      state.value = LogSpyConnection.online;
      diagnostics.info('Connected to ${endpoints.server}');
      _sendRoomInfo();
      _schedulePing(generation);
    } catch (error) {
      if (generation != _generation) return;
      // A stale room id is the most common reason to fail after a server
      // restart; forceCreate covers it, but drop it if creating failed. The room
      // of the last run stays until the server itself refuses it.
      if (!_unconfirmed && (error is FormatException || error is StateError)) _room = null;
      _offline(generation, 'Could not connect to ${endpoints.server}: $error');
    }
  }

  // The room of the last run, asked for once, or else a new one.
  Future<void> _findRoom(int generation) async {
    final memory = this.memory;
    if (memory != null && !_askedMemory) {
      final address = await (_recall ??= memory.recall());
      if (generation != _generation) return;
      _askedMemory = true;
      if (address != null) {
        _room = LogSpyRoom(address: address, name: _deviceName);
        _unconfirmed = true;
        return;
      }
    }
    final room = await createRoom(
      _http,
      endpoints,
      name: _deviceName,
      project: project,
      title: title,
      secret: secret,
    );
    if (generation != _generation) return;
    _room = room;
    _unconfirmed = false;
    unawaited(memory?.save(room.address));
  }

  void _offline(int generation, String reason) {
    if (generation != _generation || _stopped) return;
    // The socket opened and ended without a `connect` frame: the server does
    // not take the room of the last run.
    if (_unconfirmed && state.value == LogSpyConnection.online) {
      _room = null;
      _unconfirmed = false;
      unawaited(memory?.forget());
    }
    _generation++;
    _clearTimers();
    _closeChannel();
    _self = null;
    _debugger = null;
    state.value = LogSpyConnection.offline;
    diagnostics.info(reason);
    final wait = _retryWait;
    final next = Duration(milliseconds: (_retryWait.inMilliseconds * 1.5).round());
    _retryWait = next > maxRetry ? maxRetry : next;
    _retryTimer = Timer(wait, () {
      if (!_stopped) unawaited(_connect());
    });
  }

  void _onFrame(Object? data, int generation) {
    if (generation != _generation) return;
    _schedulePing(generation);
    if (data is! String) return;
    Object? frame;
    try {
      frame = jsonDecode(data);
    } catch (_) {
      return;
    }
    if (frame is! Map) return;
    final type = frame['type'];
    final content = frame['content'];
    try {
      switch (type) {
        case 'connect':
          if (_unconfirmed) {
            _unconfirmed = false;
            onRoomConfirmed?.call();
          }
          if (content is Map) {
            _self = content['selfConnection'];
            final peers = content['roomConnections'];
            _debugger = peers is List
                ? peers.cast<Object?>().firstWhere(
                      (c) => c is Map && c['userId'] == 'Debugger',
                      orElse: () => null,
                    )
                : null;
            if (_debugger != null) onDebuggerJoined();
          }
        case 'join':
          final connection = content is Map ? content['connection'] : null;
          if (connection is Map && connection['userId'] == 'Debugger') {
            _debugger = connection;
            onDebuggerJoined();
          }
        case 'leave':
          final connection = content is Map ? content['connection'] : null;
          if (connection is Map && connection['userId'] == 'Debugger') {
            _debugger = null;
          }
        case 'message':
          if (content is! Map) return;
          final message = content['data'];
          final to = content['to'];
          final self = _self;
          if (message is! Map || to is! Map || self is! Map) return;
          if (to['address'] != self['address']) return;
          final requestType = message['type'];
          if (requestType is! String || !isInteractiveType(requestType)) return;
          if (requestType == 'debugger-online') {
            _flush(message['data'], content['from']);
          }
          onRequest(LogSpyPanelRequest(requestType, message['data'], content['from']));
        case 'close':
        case 'error':
          _offline(generation, 'Server ended the session ($type)');
      }
    } catch (error) {
      diagnostics.warn('Could not handle a panel message: $error');
    }
  }

  void _flush(Object? data, Object? to) {
    final latestId = data is Map ? data['latestId'] : null;
    var start = 0;
    if (latestId != null) {
      // From the first frame with that id: a request's later updates share
      // its id, and the panel de-duplicates what it already has.
      var index = 0;
      for (final (frame, _) in _history) {
        final message = (frame['content'] as Map?)?['data'];
        final payload = message is Map ? message['data'] : null;
        if (payload is Map && payload['id'] == latestId) {
          start = index;
          break;
        }
        index++;
      }
    }
    for (final (frame, _) in _history.skip(start)) {
      final message = (frame['content'] as Map?)?['data'];
      if (message is Map<String, Object?>) {
        _send(unicastFrame(message, _self, to));
      }
    }
  }

  String _sentTags = '';

  Map<String, String> _extraTags() {
    try {
      return extraTags?.call() ?? const {};
    } catch (_) {
      return const {};
    }
  }

  /// Sends the room info again if the extra tags changed since the last send.
  void refreshTags() {
    if (state.value == LogSpyConnection.online && jsonEncode(_extraTags()) != _sentTags) {
      _sendRoomInfo();
    }
  }

  void _sendRoomInfo() {
    final extra = _extraTags();
    _sentTags = jsonEncode(extra);
    _send({
      'type': 'updateRoomInfo',
      'content': {
        'info': {
          'name': _deviceName,
          'group': project,
          'tags': {...extra, 'title': title, 'name': _deviceName, 'group': project},
        },
      },
    });
  }

  void _schedulePing(int generation) {
    _pingTimer?.cancel();
    _pongTimer?.cancel();
    _pingTimer = Timer(heartbeat, () {
      if (generation != _generation) return;
      _send({'type': 'ping', 'content': null});
      _pongTimer = Timer(heartbeat, () {
        _offline(generation, 'No answer from the server for ${heartbeat.inSeconds * 2} s');
      });
    });
  }

  void _send(Map<String, Object?> frame) {
    final channel = _channel;
    if (channel == null) return;
    try {
      channel.sink.add(jsonEncode(frame, toEncodable: _fallback));
    } catch (error) {
      diagnostics.warn('Dropped a message LOGSPY could not encode: $error');
    }
  }

  static Object? _fallback(Object? value) {
    try {
      return value.toString();
    } catch (_) {
      return null;
    }
  }

  void _clearTimers() {
    _pingTimer?.cancel();
    _pongTimer?.cancel();
    _retryTimer?.cancel();
    _pingTimer = _pongTimer = _retryTimer = null;
  }

  void _closeChannel() {
    unawaited(_subscription?.cancel());
    _subscription = null;
    final channel = _channel;
    _channel = null;
    if (channel != null) {
      try {
        unawaited(channel.sink.close().catchError((Object _) {}));
      } catch (_) {}
    }
  }

  /// Number of messages the panel could still ask for.
  @visibleForTesting
  int get historyLength => _history.length;
}
