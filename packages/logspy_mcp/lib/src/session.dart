import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api.dart';

const maxConsole = 2000;
const maxNetwork = 1000;

void logErr(String message) =>
    stderr.writeln('[logspy_mcp] ${redact(message)}');

/// Data cached from one room.
class RoomCache {
  final List<Map<String, Object?>> console = [];
  final LinkedHashMap<String, Map<String, Object?>> network = LinkedHashMap();
  Map<String, Object?>? system;
  Map<String, Object?>? clientInfo;
  final Map<String, List<Object?>> storage = {};

  void addConsole(Map<String, Object?> item) {
    final id = item['id'];
    if (id != null && console.any((c) => c['id'] == id)) return;
    console.add(item);
    if (console.length > maxConsole) {
      console.removeRange(0, console.length - maxConsole);
    }
  }

  void addNetwork(Map<String, Object?> item) {
    final id = '${item['id']}';
    network.remove(id);
    network[id] = item;
    while (network.length > maxNetwork) {
      network.remove(network.keys.first);
    }
  }

  /// Latest state per request, oldest start first.
  List<Map<String, Object?>> networkSorted() {
    final list = network.values.toList();
    list.sort(
      (a, b) => ((a['startTime'] as num?) ?? 0).compareTo(
        (b['startTime'] as num?) ?? 0,
      ),
    );
    return list;
  }
}

const _joinError =
    'Could not join the room. It may have closed, or the server refused the '
    'connection. Call list_devices for current addresses.';

/// One debugger connection to a room. Read-only: it never sends `debug`.
class RoomSession {
  RoomSession._(this.address, this._channel);

  final String address;
  final WebSocketChannel _channel;
  final RoomCache cache = RoomCache();
  final _closed = Completer<void>();
  final _ready = Completer<void>();

  Map<String, Object?>? _self;
  bool _refused = false;
  Map<String, Object?>? _client;
  String? _requestedFor;
  Timer? _settle;
  Timer? _ping;
  DateTime lastUsed = DateTime.now();

  /// True while the device (userId Client) is in the room.
  bool get deviceOnline => _client != null;
  bool get isClosed => _closed.isCompleted;
  Future<void> get done => _closed.future;

  /// True when the server never let us into the room.
  bool get joinFailed => _self == null && (_refused || isClosed);

  static Future<RoomSession> connect(
    Uri url, {
    Map<String, String> headers = const {},
  }) async {
    final channel = IOWebSocketChannel.connect(
      url,
      headers: headers,
      connectTimeout: const Duration(seconds: 10),
    );
    try {
      await channel.ready;
    } catch (_) {
      // The error text holds the full URL, secret included.
      throw LogspyException(_joinError);
    }
    final session = RoomSession._(
      url.queryParameters['address'] ?? '',
      channel,
    );
    session._listen();
    return session;
  }

  void _listen() {
    _channel.stream.listen(
      _onFrame,
      onError: (Object e) => logErr('socket error for $address: $e'),
      onDone: _onDone,
      cancelOnError: false,
    );
    _ping = Timer.periodic(const Duration(seconds: 10), (_) {
      _send({'type': 'ping', 'content': null});
    });
  }

  void _onDone() {
    _ping?.cancel();
    _settle?.cancel();
    if (!_closed.isCompleted) _closed.complete();
    if (!_ready.isCompleted) _ready.complete();
  }

  void _send(Map<String, Object?> frame) {
    if (isClosed) return;
    try {
      _channel.sink.add(jsonEncode(frame));
    } catch (e) {
      logErr('send failed: $e');
    }
  }

  /// Waits for the first flush, up to [timeout].
  Future<void> waitReady([
    Duration timeout = const Duration(seconds: 2),
  ]) async {
    await _ready.future.timeout(timeout, onTimeout: () {});
  }

  void _onFrame(Object? raw) {
    Object? frame;
    try {
      frame = jsonDecode(raw is String ? raw : utf8.decode(raw as List<int>));
    } catch (_) {
      return;
    }
    if (frame is! Map) return;
    final content = frame['content'];
    try {
      switch (frame['type']) {
        case 'connect':
          if (content is Map) {
            _self = _map(content['selfConnection']);
            final conns = content['roomConnections'];
            if (conns is List) {
              for (final c in conns) {
                if (c is Map && c['userId'] == 'Client') {
                  _clientJoined(c.cast<String, Object?>());
                }
              }
            }
            if (_client == null && !_ready.isCompleted) _ready.complete();
          }
        case 'join':
          if (content is Map) {
            final c = _map(content['connection']);
            if (c != null && c['userId'] == 'Client') _clientJoined(c);
          }
        case 'leave':
          if (content is Map) {
            final c = _map(content['connection']);
            if (c != null && c['userId'] == 'Client') {
              _client = null;
              _requestedFor = null;
            }
          }
        case 'message':
        case 'broadcast':
          if (content is Map) _onMessage(frame['type'] as String, content);
        case 'close':
        case 'error':
          _refused = true;
          if (!_ready.isCompleted) _ready.complete();
          logErr(
            'server said ${frame['type']} for $address: '
            '${content is Map ? content['code'] : content}',
          );
      }
    } catch (e) {
      logErr('bad frame for $address: $e');
    }
  }

  Map<String, Object?>? _map(Object? v) =>
      v is Map ? v.cast<String, Object?>() : null;

  void _clientJoined(Map<String, Object?> client) {
    _client = client;
    if (_requestedFor == client['address']) return;
    _requestedFor = client['address'] as String?;
    _unicast({
      'type': 'debugger-online',
      'data': {'latestId': ''},
    });
    _unicast({'type': 'refresh', 'data': 'system'});
    _unicast({'type': 'refresh', 'data': 'AppStorage'});
  }

  /// Only `debugger-online` and `refresh` ever go through here.
  void _unicast(Map<String, Object?> data) {
    final type = data['type'];
    assert(type == 'debugger-online' || type == 'refresh');
    if (_client == null) return;
    _send({
      'type': 'message',
      'content': {'data': data, 'from': _self, 'to': _client},
    });
  }

  void _onMessage(String frameType, Map content) {
    final msg = _map(content['data']);
    if (msg == null || msg['role'] != 'client') return;
    if (frameType == 'message') {
      final to = _map(content['to']);
      if (_self != null && to != null && to['address'] != _self!['address']) {
        return;
      }
    }
    final data = _map(msg['data']);
    if (data == null) return;
    switch (msg['type']) {
      case 'console':
        cache.addConsole(data);
      case 'network':
        cache.addNetwork(data);
      case 'system':
        cache.system = data;
      case 'client-info':
        cache.clientInfo = data;
      case 'storage':
        final list = data['data'];
        cache.storage['${data['type'] ?? 'storage'}'] =
            list is List ? list : const [];
      default:
        return;
    }
    _bumpSettle();
  }

  void _bumpSettle() {
    if (_ready.isCompleted) return;
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 250), () {
      if (!_ready.isCompleted) _ready.complete();
    });
  }

  Future<void> close() async {
    _ping?.cancel();
    _settle?.cancel();
    try {
      await _channel.sink.close(1000, 'logspy_mcp idle');
    } catch (_) {}
    _onDone();
  }
}

/// Resolves device addresses, owns one [RoomSession] per room and closes
/// idle ones.
class SessionManager {
  SessionManager(
    this.api, {
    this.idleTimeout = const Duration(minutes: 10),
    this.readyTimeout = const Duration(seconds: 2),
  }) {
    final tick = idleTimeout ~/ 4;
    _sweeper = Timer.periodic(
      tick < const Duration(milliseconds: 50)
          ? const Duration(milliseconds: 50)
          : (tick > const Duration(seconds: 30)
              ? const Duration(seconds: 30)
              : tick),
      (_) => sweep(),
    );
  }

  final LogspyApi api;
  final Duration idleTimeout;
  final Duration readyTimeout;
  final Map<String, RoomSession> _sessions = {};
  final Map<String, Future<RoomSession>> _opening = {};
  Timer? _sweeper;

  int get openCount => _sessions.length;

  /// Finds a room by full address or unique prefix.
  Future<Map<String, Object?>> resolveRoom(String input) async {
    final wanted = Uri.decodeComponent(input.trim()).split('#').first;
    if (wanted.isEmpty) throw LogspyException('address is required.');
    final rooms = await api.listRooms();
    final exact = rooms.where((r) => r['address'] == wanted).toList();
    if (exact.isNotEmpty) return exact.first;
    final partial =
        rooms.where((r) => '${r['address']}'.startsWith(wanted)).toList();
    if (partial.length == 1) return partial.first;
    if (partial.length > 1) {
      throw LogspyException(
        '"$wanted" matches ${partial.length} devices. '
        'Use the full address from list_devices.',
      );
    }
    throw LogspyException(
      'No device with address "$wanted". The room may '
      'have closed. Call list_devices for current addresses.',
    );
  }

  /// A connected session for the room, opened on first use. Calls made while
  /// it is still loading wait for it and share it.
  Future<RoomSession> session(String input) async {
    final room = await resolveRoom(input);
    final address = '${room['address']}';
    if (_sessions[address]?.isClosed ?? false) _sessions.remove(address);
    var opening = _opening[address];
    if (opening == null && !_sessions.containsKey(address)) {
      opening =
          _opening[address] = _open(address, room).whenComplete(() {
            _opening.remove(address);
          });
    }
    final s = opening == null ? _sessions[address]! : await opening;
    s.lastUsed = DateTime.now();
    return s;
  }

  Future<RoomSession> _open(String address, Map<String, Object?> room) async {
    final headers = await api.socketHeaders();
    final created = await RoomSession.connect(
      api.socketUri(address, '${room['password'] ?? ''}'),
      headers: headers,
    );
    _sessions[address] = created;
    unawaited(
      created.done.then((_) {
        if (_sessions[address] == created) _sessions.remove(address);
      }),
    );
    await created.waitReady(readyTimeout);
    if (created.joinFailed) {
      _sessions.remove(address);
      unawaited(created.close());
      throw LogspyException(_joinError);
    }
    return created;
  }

  void sweep() {
    final now = DateTime.now();
    for (final s in _sessions.values.toList()) {
      if (now.difference(s.lastUsed) >= idleTimeout) {
        logErr('closing idle room ${s.address}');
        _sessions.remove(s.address);
        unawaited(s.close());
      }
    }
  }

  Future<void> dispose() async {
    _sweeper?.cancel();
    final all = _sessions.values.toList();
    _sessions.clear();
    await Future.wait(all.map((s) => s.close()));
  }
}
