import 'dart:async';
import 'dart:collection';

import 'package:flutter/widgets.dart';

import '../capture/console.dart';
import '../capture/errors.dart';
import '../capture/network/io_capture.dart';
import '../capture/network/recorder.dart';
import '../capture/storage.dart';
import '../capture/system.dart';
import '../format/text.dart';
import '../model/entries.dart';
import '../model/store.dart';
import '../platform/last_run_store.dart';
import '../platform/platform.dart' as platform;
import '../protocol/atoms.dart';
import '../protocol/messages.dart';
import '../recording/last_run.dart';
import '../recording/recorder.dart';
import '../transport/room.dart';
import '../transport/socket.dart';
import 'config.dart';
import 'ids.dart';
import 'internal_log.dart';
import 'version.dart';

/// The running LOGSPY instance. One per app. Everything public goes through
/// `LogSpy`; add-ons use `package:logspy/integration.dart`.
class LogSpyRuntime {
  LogSpyRuntime._(this.config)
      : endpoints = LogSpyEndpoints(
          config.server,
          ssl: config.ssl ??
              (LogSpyEndpoints.hasTlsScheme(config.server) ||
                  (platform.isWeb && platform.pageIsHttps)),
        ) {
    network = NetworkRecorder(this);
    console = ConsoleCapture(this);
    recorder = LogSpyRecorder(this);
    socket = LogSpySocket(
      endpoints: endpoints,
      project: config.project,
      title: config.title ?? 'Flutter app',
      secret: config.secret,
      diagnostics: diagnostics,
      onRequest: _onPanelRequest,
      onDebuggerJoined: _sendClientInfo,
    );
  }

  static LogSpyRuntime? _instance;

  /// The running instance, or null when LOGSPY is off.
  static LogSpyRuntime? get instance => _instance;

  /// Starts LOGSPY with [config] once. Later calls return the same instance.
  static LogSpyRuntime? ensure(LogSpyConfig config) {
    if (_instance != null) return _instance;
    if (!config.canConnect) return null;
    final runtime = LogSpyRuntime._(config);
    _instance = runtime;
    runtime._install();
    return runtime;
  }

  /// A runtime with no hooks, socket or timers, for widget and unit tests.
  /// With [activate] it also becomes [instance], so `LogSpy` and add-ons
  /// see it.
  @visibleForTesting
  static LogSpyRuntime forTest(LogSpyConfig config, {bool activate = false}) {
    final runtime = LogSpyRuntime._(config);
    if (activate) _instance = runtime;
    return runtime;
  }

  /// Stops and forgets the instance. For tests.
  @visibleForTesting
  static void reset() {
    final runtime = _instance;
    _instance = null;
    runtime?._uninstall();
  }

  /// The config LOGSPY started with.
  final LogSpyConfig config;

  /// Server addresses.
  final LogSpyEndpoints endpoints;

  /// LOGSPY's own messages.
  final LogSpyDiagnostics diagnostics = LogSpyDiagnostics();

  /// What the on-device viewer shows.
  final LogSpyStore store = LogSpyStore();

  /// Turns values into panel atoms.
  final AtomEncoder atoms = AtomEncoder();

  /// The connection to the server.
  late final LogSpySocket socket;

  /// Network capture.
  late final NetworkRecorder network;

  /// Console capture.
  late final ConsoleCapture console;

  /// Recording buffer and upload.
  late final LogSpyRecorder recorder;

  /// The end of this run and of the previous one, when LOGSPY is running.
  LastRunKeeper? lastRun;

  /// Device facts, once known.
  SystemSnapshot? system;

  /// The name of the route on top, for the console `url` field.
  String currentRoute = '';

  /// Whether capture is paused by [LogSpy.pause].
  bool paused = false;

  /// Asks the viewer to open. The overlay listens.
  final ValueNotifier<int> openViewerRequests = ValueNotifier(0);

  ErrorHooks? _errorHooks;
  AppLifecycleListener? _lifecycle;
  bool _started = false;
  Timer? _readyTimer;

  String get _deviceName => buildDeviceName(system);

  void _install() {
    safely(() {
      final keeper = LastRunKeeper(
        this,
        createLastRunStore(config.project),
        keep: config.keepLastRun,
      );
      lastRun = keeper;
      if (config.keepLastRun) recorder.onItem = keeper.add;
      if (config.capture.errors) _errorHooks = ErrorHooks.install(this);
      if (config.capture.debugPrint) console.installDebugPrint();
      if (config.capture.network && config.capture.ioHttpClient) {
        installIoHttpCapture(this);
      }
    });
    _waitForBinding();
  }

  void _uninstall() {
    _readyTimer?.cancel();
    safely(() {
      _errorHooks?.uninstall();
      console.uninstallDebugPrint();
      uninstallIoHttpCapture();
      _lifecycle?.dispose();
      lastRun?.dispose();
      socket.stop();
    });
  }

  /// Polls until the app's binding exists. LOGSPY never creates the binding
  /// itself, so it never causes a zone mismatch.
  void _waitForBinding() {
    var tries = 0;
    void check() {
      if (_started) return;
      if (bindingReady) {
        unawaited(_start());
        return;
      }
      if (++tries > 600) {
        diagnostics.warn('Flutter never started (no runApp within 60 s). LOGSPY stays idle.');
        return;
      }
      _readyTimer = Timer(const Duration(milliseconds: 100), check);
    }

    scheduleMicrotask(check);
  }

  /// Whether `WidgetsBinding.instance` exists.
  static bool get bindingReady {
    try {
      WidgetsBinding.instance;
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Called by the overlay and navigator observer, which only run once the
  /// binding exists.
  void onBindingReady() {
    if (!_started) unawaited(_start());
  }

  Future<void> _start() async {
    if (_started) return;
    _started = true;
    _readyTimer?.cancel();
    try {
      await store.loadSettings();
      system = await SystemSnapshot.collect().timeout(
        const Duration(seconds: 3),
        onTimeout: SystemSnapshot.fallback,
      );
    } catch (_) {
      system = SystemSnapshot.fallback();
    }
    if (config.title == null) {
      final appName = system?.sections['App']?['Name'];
      if (appName != null && appName.trim().isNotEmpty) socket.retitle(appName.trim());
    }
    // Not awaited: connecting does not wait for the disk.
    unawaited(lastRun?.start());
    safely(() => recorder.add('system', system!.toWire(_deviceName)));
    socket.start(_deviceName);
    safely(() {
      _lifecycle = AppLifecycleListener(onResume: socket.retryNow);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _errorHooks?.check();
        Timer(const Duration(seconds: 5), () => _errorHooks?.check());
      });
    });
  }

  /// Records an error that reached LOGSPY's zone uncaught. On the web this is
  /// the only way to see them: Flutter web never calls
  /// `PlatformDispatcher.onError`.
  void recordZoneError(Object error, StackTrace stack) => _errorHooks?.recordUncaught(error, stack);

  /// Runs [body] and swallows anything it throws into diagnostics.
  void safely(void Function() body) {
    try {
      body();
    } catch (error) {
      diagnostics.warn('Internal error, ignored: $error');
    }
  }

  // ---------------------------------------------------------------------
  // Output

  /// Records a console line and sends it to the panel. Dropped while
  /// [paused], unless [ignorePause] says it was captured before the pause.
  void emitLog({
    required LogSpyLevel level,
    required List<Object?> parts,
    required LogSpySource source,
    String? tag,
    String? stackTrace,
    bool ignorePause = false,
  }) {
    if (paused && !ignorePause) return;
    safely(() {
      final id = randomId();
      final time = DateTime.now();
      final text = cleanPrinted(parts.map(safeToString).join(' '));
      final entry = LogSpyLogEntry(
        id: id,
        time: time,
        level: level,
        text: text,
        source: source,
        tag: tag,
        stackTrace: stackTrace,
      );
      store.addLog(entry);
      final logs = [
        if (tag != null) atoms.encode('[$tag]'),
        for (final p in parts) p is String ? atoms.encode(cleanPrinted(p)) : atoms.encode(p),
        if (stackTrace != null && stackTrace.isNotEmpty) atoms.encode(stackTrace),
      ];
      final message = makeMessage('console', {
        'id': id,
        'logType': level.wireName,
        'logs': logs,
        'time': time.millisecondsSinceEpoch,
        'url': currentRoute,
      });
      socket.broadcast(message);
      if (store.keeps(entry)) recorder.add('console', message['data']);
    });
  }

  /// Sends a request update to the panel and the viewer. Dropped while
  /// [paused], unless [finishing] a request that started before the pause,
  /// so its row does not stay pending.
  void emitNetwork(LogSpyNetworkEntry entry, {bool finishing = false}) {
    if (paused && !finishing) return;
    safely(() {
      entry.revision++;
      store.upsertRequest(entry);
      final data = entry.toWire();
      socket.broadcast(makeMessage('network', data));
      if (entry.isDone && store.settings.keepLogs) recorder.add('network', data);
    });
  }

  /// Records a navigation step. The panel reads it from a console marker.
  void emitRoute(LogSpyRouteEntry entry) {
    if (paused) return;
    safely(() {
      if (entry.kind == 'page' && entry.operation != 'pop' && entry.operation != 'remove') {
        currentRoute = entry.address.isNotEmpty ? entry.address : entry.name;
      }
      store.addRoute(entry);
      final marker = makeMessage('console', {
        'logType': 'debug',
        'logs': [atoms.encode(entry.toMarker())],
        'time': entry.time.millisecondsSinceEpoch,
        'url': currentRoute,
      });
      socket.broadcast(marker);
      if (store.settings.keepLogs) recorder.add('console', marker['data']);
    });
  }

  // ---------------------------------------------------------------------
  // Panel requests

  void _sendClientInfo() {
    socket.broadcast(
      keep: false,
      makeMessage('client-info', {
        'sdk': 'logspy',
        'isDevTools': false,
        'ua': _deviceName,
        'plugins': [
          'ConsolePlugin',
          if (config.capture.network) 'NetworkPlugin',
          'SystemPlugin',
          if (config.capture.storage) 'StoragePlugin',
        ],
      }),
    );
  }

  void _onPanelRequest(LogSpyPanelRequest request) {
    safely(() {
      switch (request.type) {
        case 'refresh':
          final what = request.data;
          if (what == 'system') {
            socket.reply(
              makeMessage('system', (system ?? SystemSnapshot.fallback()).toWire(_deviceName)),
              request.from,
            );
          } else if (config.capture.storage &&
              (what == 'AppStorage' || what == 'asyncStorage' || what == 'mpStorage')) {
            unawaited(readStorage().then((data) {
              socket.reply(makeMessage('storage', data), request.from);
            }).catchError((Object _) {}));
          }
        case 'atom-detail':
          final id = request.data;
          if (id is String) {
            socket.reply(
                makeMessage('atom-detail-$id', atoms.detail(id), withId: false), request.from);
          }
        case 'atom-getter':
          final data = request.data;
          final id = data is Map ? data['id'] : null;
          if (id is String) {
            socket.reply(
                makeMessage('atom-getter-$id', atoms.encode(null), withId: false), request.from);
          }
        case 'debug':
          socket.reply(
            makeMessage('console', {
              'logType': 'warn',
              'logs': [
                atoms.encode(
                    'LOGSPY cannot run code sent from the panel: Dart does not evaluate code at runtime.')
              ],
              'time': DateTime.now().millisecondsSinceEpoch,
              'url': currentRoute,
            }),
            request.from,
          );
      }
    });
  }

  /// The panel link for this device, once the room exists.
  String? get debugLink {
    final room = socket.room;
    if (room == null) return null;
    return endpoints.debugLink(address: room.address, project: config.project);
  }
}

/// The room name the panel parses: `{os}/{version} logspy/{logspyVersion}`.
String buildDeviceName(SystemSnapshot? system) {
  final os = system?.os ?? platform.osName;
  final version = (system?.osVersion ?? platform.osVersion).trim();
  return '$os/${version.isEmpty ? '0' : version} logspy/$logspyVersion';
}

/// Lines `print` produced shortly after LOGSPY already took them from
/// `debugPrint` or an add-on; used to drop duplicates.
class RecentLines {
  /// Creates an empty set.
  RecentLines({this.ttl = const Duration(seconds: 10), this.max = 2000});

  /// How long a line is remembered.
  final Duration ttl;

  /// Most lines remembered.
  final int max;

  final ListQueue<(String, DateTime)> _items = ListQueue();

  /// Remembers [line].
  void add(String line) {
    _items.add((line, DateTime.now()));
    while (_items.length > max) {
      _items.removeFirst();
    }
  }

  /// Forgets and returns true if [line] was remembered.
  bool take(String line) {
    final cutoff = DateTime.now().subtract(ttl);
    while (_items.isNotEmpty && _items.first.$2.isBefore(cutoff)) {
      _items.removeFirst();
    }
    for (final item in _items) {
      if (item.$1 == line) {
        _items.remove(item);
        return true;
      }
    }
    return false;
  }

  /// Forgets and returns true if every line of [text] was remembered.
  /// Otherwise forgets nothing. Each remembered line is used once.
  bool takeLines(String text) {
    final taken = <String>[];
    for (final line in text.split('\n')) {
      if (!take(line)) {
        taken.forEach(add);
        return false;
      }
      taken.add(line);
    }
    return true;
  }

  /// Whether any remembered text appears inside [text], without forgetting.
  bool containedIn(String text) {
    final cutoff = DateTime.now().subtract(ttl);
    return _items
        .any((item) => item.$2.isAfter(cutoff) && item.$1.isNotEmpty && text.contains(item.$1));
  }
}
