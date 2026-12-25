import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../capture/console.dart';
import '../capture/errors.dart';
import '../capture/network/io_capture.dart';
import '../capture/network/recorder.dart';
import '../capture/storage.dart';
import '../capture/system.dart';
import '../format/scrubber.dart';
import '../format/text.dart';
import '../model/entries.dart';
import '../model/store.dart';
import '../model/websocket_entry.dart';
import '../platform/last_run_store.dart';
import '../platform/platform.dart' as platform;
import '../platform/room_store.dart';
import '../protocol/atoms.dart';
import '../protocol/messages.dart';
import '../recording/last_run.dart';
import '../recording/recorder.dart';
import '../transport/room.dart';
import '../transport/room_memory.dart';
import '../transport/socket.dart';
import '../ui/customization.dart';
import 'actions.dart';
import 'commands.dart';
import 'config.dart';
import 'ids.dart';
import 'internal_log.dart';
import 'policy.dart';
import 'version.dart';

/// The running LOGSPY instance. One per app. Everything public goes through
/// `LogSpy`; add-ons use `package:logspy/integration.dart`.
class LogSpyRuntime {
  LogSpyRuntime._(
    this.config, {
    http.Client? httpClient,
    LogSpyChannelFactory? channelFactory,
    LogSpyRoomMemory? roomMemory,
    bool rememberRoom = false,
  })  : _http = httpClient ?? http.Client(),
        endpoints = LogSpyEndpoints(config.server,
            ssl: config.ssl ??
                (LogSpyEndpoints.hasTlsScheme(config.server) ||
                    (platform.isWeb && platform.pageIsHttps))),
        tracking = ValueNotifier(config.tracking == LogSpyTracking.always),
        _holding = config.tracking == LogSpyTracking.onDemand {
    diagnostics.scrub = (message) => scrubber.text(message);
    actions = LogSpyActions(this);
    commands = LogSpyCommands(this);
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
      extraTags: roomTags,
      beforeJoin: refreshPolicy,
      httpClient: _http,
      channelFactory: channelFactory,
      memory: roomMemory ??
          (rememberRoom
              ? LogSpyRoomMemory(
                  store: createRoomStore(config.project),
                  server: endpoints.httpBase,
                  locked: _locked,
                )
              : null),
      onRoomConfirmed: changed,
    );
  }

  // Whether the room asks for a secret.
  bool get _locked => config.secret?.isNotEmpty ?? false;

  static LogSpyRuntime? _instance;

  /// The running instance, or null when LOGSPY is off.
  static LogSpyRuntime? get instance => _instance;

  /// Starts LOGSPY with [config] once. Later calls return the same instance.
  static LogSpyRuntime? ensure(LogSpyConfig config) {
    if (_instance != null) return _instance;
    if (!config.canConnect) return null;
    final runtime = LogSpyRuntime._(config, rememberRoom: true);
    _instance = runtime;
    runtime._install();
    return runtime;
  }

  /// A runtime with no hooks, socket or timers, for widget and unit tests.
  /// With [activate] it also becomes [instance], so `LogSpy` and add-ons
  /// see it. [httpClient] and [channelFactory] let a test drive the socket.
  /// No room is remembered unless a test passes [roomMemory].
  @visibleForTesting
  static LogSpyRuntime forTest(
    LogSpyConfig config, {
    bool activate = false,
    http.Client? httpClient,
    LogSpyChannelFactory? channelFactory,
    LogSpyRoomMemory? roomMemory,
  }) {
    final runtime = LogSpyRuntime._(
      config,
      httpClient: httpClient,
      channelFactory: channelFactory,
      roomMemory: roomMemory,
    );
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
  late final AtomEncoder atoms = AtomEncoder(rules: () => scrubber);

  final http.Client _http;

  // The server's rules, and since when they have been added.
  LogSpyPolicy _policy = LogSpyPolicy.none;
  DateTime? _policySince;

  /// The capture settings that count now: the app's own with the server's
  /// privacy policy added.
  LogSpyCapture get capture => scrubber.capture;

  /// The rules of [capture].
  LogSpyScrubber get scrubber => _scrubber ??= LogSpyScrubber(_policy.applyTo(config.capture));
  LogSpyScrubber? _scrubber;

  /// Asks the server for its privacy policy. On any failure the rules that are
  /// known stay.
  Future<void> refreshPolicy() async {
    final policy = await LogSpyPolicy.fetch(_http, endpoints.privacyPolicy);
    if (policy != null) safely(() => applyPolicy(policy));
  }

  /// Adds the rules of [policy], in place of those of the one before.
  @visibleForTesting
  void applyPolicy(LogSpyPolicy policy) {
    if (policy.sameAs(_policy)) return;
    _policy = policy;
    _scrubber = null;
    changed();
    if (!policy.hides) return;
    // What was kept while these rules were not known goes out later.
    _policySince = DateTime.now();
    final rules = scrubber;
    socket.rewrite(rules.wire);
    recorder.rewrite(rules.wire);
    lastRun?.rewrite(rules.wire);
  }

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

  /// Device facts, once known. [SystemSnapshot.refreshed] has the screen as it
  /// is now.
  SystemSnapshot? system;

  /// The name of the route on top, for the console `url` field.
  String currentRoute = '';

  /// Whether capture is paused by [LogSpy.pause].
  bool paused = false;

  /// SharedPreferences key for the choice in [LogSpyTracking.onDemand].
  static const String trackingKey = 'logspy.tracking.v1';

  /// Most events held while the saved tracking choice is being read.
  static const int maxHeld = 300;

  /// Whether this device is tracked. Apart from [paused]: capture needs both.
  final ValueNotifier<bool> tracking;

  // True in on-demand mode until the choice is known. Events are held.
  bool _holding;
  bool _choseTracking = false;
  final ListQueue<void Function()> _held = ListQueue();
  final Set<LogSpyNetworkEntry> _heldRequests = Set.identity();

  /// Whether capture points should collect: not paused, and tracked or not
  /// yet known to be untracked.
  bool get accepting => !paused && (tracking.value || _holding);

  // Whether the panel may read the app's storage now.
  bool get _sharesStorage => config.capture.storage && tracking.value && !paused;

  /// The app's actions.
  late final LogSpyActions actions;

  /// Slash commands from the panel.
  late final LogSpyCommands commands;

  /// Notifies the on-device UI after tracking, recording or the actions
  /// change. Later in the same tick, so a change made during a build is safe.
  final ChangeNotifier changes = _Changes();
  bool _changePending = false;

  /// The id passed to `LogSpy.identify`.
  String? get userId => _userId;
  String? _userId;

  /// The traits passed to `LogSpy.identify`.
  Map<String, String> get traits => _traits;
  Map<String, String> _traits = const {};

  /// The look of the on-device UI.
  LogSpyUi get look => _look ?? config.ui ?? const LogSpyUi();
  LogSpyUi? _look;

  /// Notifies the on-device UI after [look] changes, later in the same tick.
  final ChangeNotifier lookChanges = _Changes();

  /// Failures of app-supplied UI code already written to [diagnostics].
  final Set<String> reportedUiErrors = {};

  /// Replaces [look].
  void setUi(LogSpyUi ui) {
    _look = ui;
    reportedUiErrors.clear();
    scheduleMicrotask(() => safely((lookChanges as _Changes).notify));
  }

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
    _held.clear();
    _heldRequests.clear();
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
      await loadTracking();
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
    recordSystem();
    socket.start(_deviceName);
    safely(() {
      _lifecycle = AppLifecycleListener(onResume: () {
        socket.retryNow();
        recordSystem();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _errorHooks?.check();
        Timer(const Duration(seconds: 5), () => _errorHooks?.check());
      });
    });
  }

  /// Puts the device facts, as they are now, in the place of those the
  /// recording has.
  void recordSystem() => safely(() {
        final now = system?.refreshed();
        if (now != null) recorder.add('system', now.toWire(_deviceName));
      });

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
  // Tracking, identity and room tags

  /// Tells the panel and the on-device UI that a tag may have changed.
  /// Changes made in the same tick are sent once.
  void changed() {
    if (_changePending) return;
    _changePending = true;
    scheduleMicrotask(() {
      _changePending = false;
      safely(() {
        socket.refreshTags();
        (changes as _Changes).notify();
      });
    });
  }

  /// Turns tracking on or off. Leaves [paused] alone.
  void setTracking(bool on) {
    safely(() {
      final remember = config.tracking == LogSpyTracking.onDemand;
      if (remember) _choseTracking = true;
      if (_holding) {
        _settle(on);
      } else if (on != tracking.value) {
        if (!on) {
          // What was printed before this moment still counts.
          safely(console.flush);
          recorder.stop();
        }
        tracking.value = on;
        changed();
      }
      // Before the binding exists, loadTracking saves it.
      if (remember && bindingReady) unawaited(_saveTracking());
    });
  }

  Future<void> _saveTracking() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(trackingKey, tracking.value);
    } catch (_) {}
  }

  /// Reads the saved choice in [LogSpyTracking.onDemand], then replays or
  /// drops the held events. A choice made meanwhile wins and is saved.
  @visibleForTesting
  Future<void> loadTracking() async {
    if (config.tracking != LogSpyTracking.onDemand) return;
    if (_choseTracking) return _saveTracking();
    var saved = false;
    try {
      final prefs = await SharedPreferences.getInstance().timeout(const Duration(seconds: 3));
      saved = prefs.getBool(trackingKey) ?? false;
    } catch (_) {}
    if (_holding) safely(() => _settle(saved));
  }

  void _settle(bool on) {
    _holding = false;
    if (on) {
      for (final publish in _held) {
        safely(publish);
      }
      tracking.value = true;
    } else {
      console.discard();
      for (final entry in _heldRequests) {
        entry.dropped = true;
      }
    }
    _held.clear();
    _heldRequests.clear();
    changed();
  }

  // For what is listed together with printed lines.
  void _inOrder(void Function() publish) => console.inOrder(() => _deliver(publish));

  void _deliver(void Function() publish) {
    if (!_holding) return publish();
    _held.add(publish);
    if (_held.length > maxHeld) _held.removeFirst();
  }

  /// Starts a recording, turning tracking on first if needed.
  void startRecording() {
    setTracking(true);
    // Lines printed before this moment do not belong to the recording.
    safely(console.flush);
    safely(recorder.start);
  }

  /// Sets who is using the device. A null or blank [userId] forgets.
  void identify(String? userId, {Map<String, String> traits = const {}}) {
    safely(() {
      // Patterns only: what the app calls a trait is up to the app.
      final id = cutText(scrubber.patterns(userId?.trim() ?? ''), 80);
      final kept = <String, String>{};
      if (id.isNotEmpty) {
        for (final trait in traits.entries) {
          if (kept.length >= 10) break;
          final key = cutText(trait.key.trim(), 40);
          if (key.isNotEmpty) kept[key] = cutText(scrubber.patterns(trait.value), 80);
        }
      }
      _userId = id.isEmpty ? null : id;
      _traits = Map.unmodifiable(kept);
      changed();
    });
  }

  /// The room tags besides `title`, `name` and `group`.
  Map<String, String> roomTags() {
    final started = recorder.startedAt;
    final names = actions.names;
    // Without these tags the panel shows no controls.
    final control = config.remoteControl;
    return {
      if (control) 'tracking': tracking.value ? 'on' : 'off',
      if (control && started != null) 'recording': '${started.millisecondsSinceEpoch}',
      if (_userId != null) 'user': scrubber.patterns(_userId!),
      if (_traits.isNotEmpty)
        'traits': jsonEncode({for (final e in _traits.entries) e.key: scrubber.patterns(e.value)}),
      'privacy': '${_policy.version}',
      if (control && names.isNotEmpty)
        'actions': jsonEncode(names.take(LogSpyActions.maxListed).toList()),
    };
  }

  // ---------------------------------------------------------------------
  // Output

  /// Records a console line and sends it to the panel. Dropped while
  /// tracking is off, and while [paused] unless [ignorePause] says it was
  /// captured before the pause. [time] and [page] are those of the line, when
  /// it was not written just now.
  void emitLog({
    required LogSpyLevel level,
    required List<Object?> parts,
    required LogSpySource source,
    String? tag,
    String? stackTrace,
    DateTime? time,
    String? page,
    bool ignorePause = false,
  }) {
    // What the app's console redactor logs would come back to it.
    if (LogSpyScrubber.busy) return;
    if (paused && !ignorePause) return;
    if (!tracking.value && !_holding) return;
    safely(() {
      final id = randomId();
      final writtenAt = time ?? DateTime.now();
      final rules = scrubber;
      final route = rules.text(page ?? currentRoute);
      // Before they are joined or turned into atoms.
      final values = rules.parts(parts);
      final text = wellFormed(
        rules.console(
          cleanPrinted(
            values.map((p) => safeToString(rules.plain(p))).join(' '),
          ),
        ),
      );
      final safeTag = tag == null ? null : wellFormed(rules.console(tag));
      final stack = stackTrace == null ? null : rules.console(stackTrace);
      final entry = LogSpyLogEntry(
        id: id,
        time: writtenAt,
        level: level,
        text: text,
        source: source,
        tag: safeTag,
        stackTrace: stack,
      );
      _inOrder(() {
        store.addLog(entry);
        final logs = [
          if (safeTag != null) atoms.encode('[$safeTag]', raw: true),
          for (final p in values) p is String ? atoms.encode(cleanPrinted(p)) : atoms.encode(p),
          if (stack != null && stack.isNotEmpty) atoms.encode(stack, raw: true),
        ];
        final message = makeMessage('console', {
          'id': id,
          'logType': level.wireName,
          'logs': logs,
          'time': writtenAt.millisecondsSinceEpoch,
          'url': route,
        });
        socket.broadcast(message);
        if (_records || store.keeps(entry)) {
          recorder.add('console', message['data'], time: writtenAt);
        }
      });
    });
  }

  /// Sends a request update to the panel and the viewer. Dropped while
  /// [paused] or not tracked, unless [finishing] a request that started
  /// before that, so its row does not stay pending.
  void emitNetwork(LogSpyNetworkEntry entry, {bool finishing = false}) {
    if (entry.dropped || (!finishing && !accepting)) return;
    safely(() {
      if (!_holding) return _publishNetwork(entry);
      if (entry is LogSpyWebSocketEntry) {
        // Each update is a message or a change of its own, so it is held as it
        // is now.
        _heldRequests.add(entry);
        final (data, done) = (entry.toWire(), entry.isDone);
        return _deliver(() => _publishNetwork(entry, data: data, done: done));
      }
      // Held once; the entry carries its latest state when replayed.
      if (_heldRequests.add(entry)) _deliver(() => _publishNetwork(entry));
    });
  }

  // A recording someone started keeps everything, whatever the device's
  // "keep" settings say.
  bool get _records => recorder.recording.value;

  void _publishNetwork(LogSpyNetworkEntry entry, {Map<String, Object?>? data, bool? done}) {
    entry.revision++;
    store.upsertRequest(entry);
    data ??= entry.toWire();
    // Started before the server's rules were known.
    if (_policySince case final since? when entry.startTime.isBefore(since)) {
      data = scrubber.wire(data)! as Map<String, Object?>;
    }
    socket.broadcast(makeMessage('network', data));
    if ((done ?? entry.isDone) && (_records || store.settings.keepLogs)) {
      recorder.add('network', data, time: entry.endTime);
    }
  }

  /// Records a navigation step, with the [page] that is on top after it when
  /// that is known. The panel reads the step from a console marker.
  void emitRoute(LogSpyRouteEntry entry, {String? page}) {
    // Followed even while nothing is recorded, so later lines name the right
    // page.
    if (page != null) currentRoute = scrubber.text(page);
    if (!accepting) return;
    safely(() {
      final route = currentRoute;
      final rules = scrubber;
      final safe = LogSpyRouteEntry(
        time: entry.time,
        operation: entry.operation,
        kind: entry.kind,
        name: rules.text(entry.name),
        isNamed: entry.isNamed,
        address: rules.text(entry.address),
      );
      _inOrder(() {
        store.addRoute(safe);
        final marker = makeMessage('console', {
          'logType': 'debug',
          // Its fields were scrubbed one by one, so no pattern eats into the
          // next.
          'logs': [atoms.encode(safe.toMarker(), raw: true)],
          'time': safe.time.millisecondsSinceEpoch,
          'url': route,
        });
        socket.broadcast(marker);
        if (_records || store.settings.keepLogs) {
          recorder.add('console', marker['data'], time: entry.time);
        }
      });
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
              makeMessage(
                  'system', (system ?? SystemSnapshot.fallback()).refreshed().toWire(_deviceName)),
              request.from,
            );
          } else if (_sharesStorage &&
              (what == 'AppStorage' || what == 'asyncStorage' || what == 'mpStorage')) {
            unawaited(readStorage(redactKeys: capture.redactBodyKeys, redactor: capture.redactor)
                .then((data) {
              // The app may have paused while it was read.
              if (_sharesStorage) socket.reply(makeMessage('storage', data), request.from);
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
          commands.handle(request.data, request.from);
      }
    });
  }

  /// The panel link for this device, once the room exists.
  String? get debugLink {
    final room = socket.room;
    if (room == null) return null;
    return endpoints.debugLink(address: room.address, project: config.project, locked: _locked);
  }
}

class _Changes extends ChangeNotifier {
  void notify() => notifyListeners();
}

/// The room name the panel parses: `{os}/{version} logspy/{logspyVersion}`.
String buildDeviceName(SystemSnapshot? system) {
  final os = system?.os ?? platform.osName;
  final version = (system?.osVersion ?? platform.osVersion).trim();
  return '$os/${version.isEmpty ? '0' : version} logspy/$logspyVersion';
}

/// A line that `print` should produce soon.
class _Expected {
  _Expected(this.text, this.added);

  final String text;
  final DateTime added;
  bool taken = false;

  /// The characters, and some for the object itself.
  int get size => text.length + 32;
}

/// Lines that LOGSPY already took from `debugPrint` or an add-on, and that
/// `print` produces as well; used to drop those copies.
class RecentLines {
  /// Creates an empty set.
  RecentLines({
    this.ttl = const Duration(seconds: 10),
    this.maxSize = 4 * 1024 * 1024,
    DateTime Function() now = DateTime.now,
  }) : _now = now;

  /// How long a line is remembered. Flutter writes a long `debugPrint` text at
  /// about 12 KB per second, so a line also stays while the ones before it
  /// keep coming.
  final Duration ttl;

  /// Most characters remembered. The oldest lines go first.
  final int maxSize;

  final DateTime Function() _now;

  // In the order they came. A taken line stays here until it is the first.
  final ListQueue<_Expected> _items = ListQueue();
  // The lines that were not taken yet, by their text.
  final Map<String, ListQueue<_Expected>> _open = {};
  int _size = 0;

  // The newest line that was taken: when it was added, and when it was taken.
  ({DateTime added, DateTime at})? _last;

  /// Remembers [line].
  void add(String line) {
    final item = _Expected(line, _now());
    _items.add(item);
    (_open[line] ??= ListQueue()).add(item);
    _size += item.size;
    while (_size > maxSize && _items.length > 1) {
      _forgetFirst();
    }
  }

  /// Forgets [text] and returns true if each of its lines was remembered.
  /// Otherwise forgets nothing. Each remembered line is used once.
  bool take(String text) {
    _forgetOld();
    final lines = text.split('\n');
    final needed = <String, int>{};
    for (final line in lines) {
      final count = needed[line] = (needed[line] ?? 0) + 1;
      if ((_open[line]?.length ?? 0) < count) return false;
    }
    for (final line in lines) {
      final item = _close(line)..taken = true;
      final last = _last;
      final isNewest = last == null || last.added.isBefore(item.added);
      _last = (added: isNewest ? item.added : last.added, at: _now());
    }
    return true;
  }

  /// Whether any remembered line appears inside [text], without forgetting.
  bool containedIn(String text) {
    _forgetOld();
    return _open.keys.any((line) => line.isNotEmpty && text.contains(line));
  }

  _Expected _close(String line) {
    final same = _open[line]!;
    final item = same.removeFirst();
    if (same.isEmpty) _open.remove(line);
    return item;
  }

  void _forgetFirst() {
    final item = _items.removeFirst();
    _size -= item.size;
    if (!item.taken) _close(item.text);
  }

  void _forgetOld() {
    final cutoff = _now().subtract(ttl);
    final last = _last;
    // Lines after the last one that came are still on their way.
    final coming = last != null && !last.at.isBefore(cutoff) ? last.added : null;
    while (_items.isNotEmpty) {
      final item = _items.first;
      final isOld = item.added.isBefore(cutoff) && (coming == null || item.added.isBefore(coming));
      if (!item.taken && !isOld) return;
      _forgetFirst();
    }
  }
}
