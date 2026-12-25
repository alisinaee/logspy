import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api.dart';
import 'device.dart';
import 'events.dart';
import 'format.dart';

const maxConsole = 2000;
const maxNetwork = 1000;

/// Page steps, and errors, kept after newer lines pushed them out of the
/// console: this many of each.
const maxKept = 500;

/// Set by the MCP server, which logs to stderr. Other users stay silent.
bool logToStderr = false;

void logErr(String message) {
  if (logToStderr) stderr.writeln('[logspy_mcp] ${redact(message)}');
}

/// Data cached from one room.
class RoomCache {
  final List<Map<String, Object?>> console = [];
  final LinkedHashMap<String, Map<String, Object?>> network = LinkedHashMap();
  Map<String, Object?>? system;
  Map<String, Object?>? clientInfo;
  final Map<String, List<Object?>> storage = {};
  // Page steps and errors that left [console]; all older than its lines.
  final List<Map<String, Object?>> _earlier = [];

  /// Every page step and error still kept, oldest first.
  List<Map<String, Object?>> get stepsAndErrors => [
    ..._earlier,
    ...console.where((c) => _isStep(c) || _isError(c)),
  ];

  static bool _isStep(Map<String, Object?> item) =>
      RouteStep.parse(consoleText(item)) != null;

  static bool _isError(Map<String, Object?> item) => item['logType'] == 'error';

  /// Returns false when the line is already cached.
  bool addConsole(Map<String, Object?> item) {
    final id = item['id'];
    if (id != null && console.any((c) => c['id'] == id)) return false;
    // A device that joins again sends its history again: a line comes back to
    // the console in its turn, and is not listed twice.
    if (id != null) _earlier.removeWhere((c) => c['id'] == id);
    console.add(item);
    while (console.length > maxConsole) {
      _keep(console.removeAt(0));
    }
    return true;
  }

  void _keep(Map<String, Object?> item) {
    final step = _isStep(item);
    if (!step && !_isError(item)) return;
    _earlier.add(item);
    bool same(Map<String, Object?> c) => step ? _isStep(c) : _isError(c);
    if (_earlier.where(same).length > maxKept) {
      _earlier.removeAt(_earlier.indexWhere(same));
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

/// Shown when the room cannot be joined.
const joinError =
    'Could not join the room. It may have closed, or the server refused the '
    'connection. List the devices for current addresses (list_devices, or '
    '`logspy devices`).';

/// Why [room] could not be joined.
String joinFailure(Map<String, Object?> room) =>
    room['useSecret'] == true
        ? '$joinError Check LOGSPY_SECRET: the room has a secret.'
        : joinError;

/// The secret to join [room] with. The server lists `-` in place of secrets,
/// so a room that has one needs [given].
String secretFor(Map<String, Object?> room, String? given) {
  final listed = '${room['secret'] ?? room['password'] ?? ''}';
  final known = listed == '-' ? '' : listed;
  if (room['useSecret'] != true) return known;
  if (given != null && given.isNotEmpty) return given;
  if (known.isNotEmpty) return known;
  throw LogspyException(
    'This room has a secret. Set LOGSPY_SECRET to the secret the app was '
    'built with.',
  );
}

/// A live, read-only view of one device.
abstract interface class DeviceSession {
  /// Room address.
  String get address;

  /// True while the app is in the room.
  bool get isOnline;

  /// Console lines received so far, oldest first.
  List<Map<String, Object?>> get console;

  /// Every page step and error received and still kept, oldest first. It goes
  /// further back than [console], which plain lines fill.
  List<Map<String, Object?>> get stepsAndErrors;

  /// Latest state of each request, oldest start first.
  List<Map<String, Object?>> get requests;

  /// The last system message, if any.
  Map<String, Object?>? get system;

  /// The last client-info message, if any.
  Map<String, Object?>? get clientInfo;

  /// Storage entries by storage type.
  Map<String, List<Object?>> get storage;

  /// What arrives from now on. Closes with the connection.
  Stream<LogspyEvent> get events;

  /// Position of the last live event, for [liveSince].
  int get mark;

  /// Live events after [mark] that are still remembered (the last 500).
  List<LogspyEvent> liveSince(int mark);

  /// Completes when the connection to the server is gone.
  Future<void> get done;
}

/// One debugger connection to a room. Read-only: it never sends `debug`.
class RoomSession implements DeviceSession {
  RoomSession._(this.address, this._channel);

  @override
  final String address;
  final WebSocketChannel _channel;
  final _events = StreamController<LogspyEvent>.broadcast(sync: false);
  final List<LogspyEvent> _live = [];
  int _sequence = 0;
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
  @override
  bool get isOnline => deviceOnline;
  bool get isClosed => _closed.isCompleted;
  @override
  Future<void> get done => _closed.future;
  @override
  Stream<LogspyEvent> get events => _events.stream;
  @override
  List<Map<String, Object?>> get console => List.unmodifiable(cache.console);
  @override
  List<Map<String, Object?>> get stepsAndErrors =>
      List.unmodifiable(cache.stepsAndErrors);
  @override
  List<Map<String, Object?>> get requests => cache.networkSorted();
  @override
  Map<String, Object?>? get system => cache.system;
  @override
  Map<String, Object?>? get clientInfo => cache.clientInfo;
  @override
  Map<String, List<Object?>> get storage => Map.unmodifiable(cache.storage);
  @override
  int get mark => _sequence;
  @override
  List<LogspyEvent> liveSince(int mark) => [
    for (final e in _live)
      if (e.sequence > mark) e,
  ];

  void _emit(
    LogspyEventKind kind,
    Map<String, Object?> data, {
    bool live = false,
  }) {
    if (_events.isClosed) return;
    final event = LogspyEvent(
      kind,
      data,
      live: live,
      sequence: live ? ++_sequence : 0,
    );
    if (live) {
      _live.add(event);
      if (_live.length > 500) _live.removeAt(0);
    }
    _events.add(event);
  }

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
      throw LogspyException(joinError);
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
    if (!_events.isClosed) unawaited(_events.close());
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
            // A connection that was cut off leaves up to 30 s later, maybe
            // after the device has joined again.
            if (c != null &&
                c['userId'] == 'Client' &&
                c['address'] == _client?['address']) {
              _client = null;
              _requestedFor = null;
              _emit(LogspyEventKind.offline, const {});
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
    final wasOffline =
        _client == null && _requestedFor == null && _self != null;
    _client = client;
    if (wasOffline) _emit(LogspyEventKind.online, const {});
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
    final live = frameType == 'broadcast';
    switch (msg['type']) {
      case 'console':
        if (cache.addConsole(data)) {
          _emit(LogspyEventKind.console, data, live: live);
        }
      case 'network':
        cache.addNetwork(data);
        _emit(LogspyEventKind.network, data, live: live);
      case 'system':
        cache.system = data;
        _emit(LogspyEventKind.system, data, live: live);
      case 'client-info':
        cache.clientInfo = data;
        _emit(LogspyEventKind.clientInfo, data, live: live);
      case 'storage':
        final list = data['data'];
        cache.storage['${data['type'] ?? 'storage'}'] =
            list is List ? list : const [];
        _emit(LogspyEventKind.storage, data, live: live);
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
    this.roomSecret,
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

  /// Secret for rooms that ask for one.
  final String? roomSecret;
  final Map<String, RoomSession> _sessions = {};
  final Map<String, Future<RoomSession>> _opening = {};
  Timer? _sweeper;

  int get openCount => _sessions.length;

  /// Live events already seen on an open session for [address], else 0.
  int markFor(String address) => _sessions[address]?.mark ?? 0;

  /// Every room the server lists, paired with its parsed form.
  Future<List<(LogspyDevice, Map<String, Object?>)>> rooms({
    String? project,
  }) async => [
    for (final r in await api.listRooms(project: project))
      (LogspyDevice.fromRoom(r), r),
  ];

  /// Finds a device by address, unique prefix, user id or title.
  Future<(LogspyDevice, Map<String, Object?>)> resolve(String input) async {
    final all = await rooms();
    final device = matchDevice([for (final r in all) r.$1], input);
    return all.firstWhere((r) => identical(r.$1, device));
  }

  /// A connected session for the room, opened on first use. Calls made while
  /// it is still loading wait for it and share it.
  Future<RoomSession> session(String input) async {
    final (device, room) = await resolve(input);
    final address = device.address;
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
    final RoomSession created;
    try {
      created = await RoomSession.connect(
        api.socketUri(address, secretFor(room, roomSecret)),
        headers: headers,
      );
    } on LogspyException catch (e) {
      if (e.message != joinError) rethrow;
      throw LogspyException(joinFailure(room));
    }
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
      throw LogspyException(joinFailure(room));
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
