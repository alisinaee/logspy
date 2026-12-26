import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../capture/console.dart';
import '../capture/errors.dart';
import '../capture/network/io_capture.dart';
import '../capture/network/mock.dart';
import '../capture/network/recorder.dart';
import '../capture/performance.dart';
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
import '../reports/event.dart';
import '../reports/reporter.dart';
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
import 'remote_settings.dart';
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
    LastRunStore? reportStore,
  })  : _http = httpClient ?? http.Client(),
        endpoints = LogSpyEndpoints(
          config.server,
          ssl: config.ssl ??
              (LogSpyEndpoints.hasTlsScheme(config.server) ||
                  (platform.isWeb && platform.pageIsHttps)),
        ),
        tracking = ValueNotifier(config.tracking == LogSpyTracking.always),
        _holding = config.tracking == LogSpyTracking.onDemand {
    diagnostics.scrub = (message) => scrubber.text(message);
    actions = LogSpyActions(this);
    commands = LogSpyCommands(this);
    network = NetworkRecorder(this);
    console = ConsoleCapture(this);
    recorder = LogSpyRecorder(this);
    reporter = LogSpyReporter(this, _http, reportStore);
    if (config.capture.performance) performance.start();
    socket = LogSpySocket(
      endpoints: endpoints,
      project: config.project,
      title: config.title ?? _unnamed,
      secret: config.secret,
      diagnostics: diagnostics,
      onRequest: _onPanelRequest,
      onDebuggerJoined: _sendClientInfo,
      extraTags: roomTags,
      beforeJoin: refreshSettings,
      onSettingsChanged: _onSettingsChanged,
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
      onRoomConfirmed: () {
        changed();
        safely(reporter.reconnected);
      },
    );
  }

  static const String _unnamed = 'Flutter app';

  // The app's name, once the device facts are known.
  String? _appName;

  /// Optional screenshot provider registered by `LogSpyOverlay`. Returns a
  /// `data:image/png;base64,...` URI, or null when unavailable/blocked.
  Future<String?> Function()? screenshotCapture;

  /// Notifier incremented when the overlay should open the issue reporter sheet.
  final ValueNotifier<int> openIssueReporterRequests = ValueNotifier<int>(0);

  /// Optional title prefill consumed once by `IssueReportSheet`.
  String? pendingIssueTitle;

  /// Optional note prefill consumed once by `IssueReportSheet`.
  String? pendingIssueNote;

  /// Opens the on-device issue screenshot reporter sheet.
  void openIssueReporter({String? title, String? note}) {
    pendingIssueTitle = title;
    pendingIssueNote = note;
    openIssueReporterRequests.value++;
  }

  /// Captures a masked screenshot (when allowed) and uploads a manual issue report.
  Future<LogSpyIssueReportResult> reportIssue({
    required String title,
    String? note,
    String severity = 'medium',
    String? screenshotDataUrl,
    String? screenshotCaption,
    bool includeScreenshot = true,
    bool includeBreadcrumbs = true,
  }) async {
    String? shot = screenshotDataUrl;
    if (shot == null && includeScreenshot && config.allowScreenshot) {
      shot = await takeScreenshot();
    }
    return reporter.submitManualReport(
      title: title,
      note: note,
      severity: severity,
      screenshotDataUrl: shot,
      screenshotCaption: screenshotCaption,
      includeBreadcrumbs: includeBreadcrumbs,
    );
  }

  /// Frame timings, jank, startup marks, and memory RSS tracker.
  final PerformanceCapture performance = PerformanceCapture();

  /// Opt-in mock / fault-injection rule registry. Active only when
  /// `config.allowNetworkMock` is true.
  final LogSpyMockRegistry mocks = LogSpyMockRegistry();

  /// Captures a PNG screenshot when allowed and not paused.
  Future<String?> takeScreenshot() async {
    if (!config.allowScreenshot || paused) return null;
    final fn = screenshotCapture;
    if (fn == null) return null;
    return fn();
  }

  /// Handles a shake signal from the host app.
  void triggerShake() {
    final cb = look.onShake;
    if (cb != null) {
      safely(cb);
      return;
    }
    if (look.reportIssueOnShake) {
      openIssueReporter();
      return;
    }
    if (look.openOnShake) openViewerRequests.value++;
  }

  // The label in the panel's device list.
  String get _title => _remoteSettings.tracking.title ?? config.title ?? _appName ?? _unnamed;

  // Whether the room asks for a secret.
  bool get _locked => config.secret?.isNotEmpty ?? false;

  static LogSpyRuntime? _instance;

  /// The running instance, or null when LOGSPY is off.
  static LogSpyRuntime? get instance => _instance;

  /// Starts LOGSPY with [config] once. Later calls return the same instance.
  static LogSpyRuntime? ensure(LogSpyConfig config) {
    if (_instance != null) return _instance;
    if (!config.enabled) return null;
    LastRunStore? reportStore;
    try {
      reportStore = createLastRunStore(config.project);
    } catch (_) {}
    final runtime = LogSpyRuntime._(config, rememberRoom: true, reportStore: reportStore);
    _instance = runtime;
    runtime._install();
    return runtime;
  }

  /// A runtime with no hooks, socket or timers, for widget and unit tests.
  /// With [activate] it also becomes [instance], so `LogSpy` and add-ons
  /// see it. [httpClient] and [channelFactory] let a test drive the socket.
  /// No room is remembered unless a test passes [roomMemory]. With [install]
  /// it also installs the hooks and starts, as [ensure] does.
  @visibleForTesting
  static LogSpyRuntime forTest(
    LogSpyConfig config, {
    bool activate = false,
    http.Client? httpClient,
    LogSpyChannelFactory? channelFactory,
    LogSpyRoomMemory? roomMemory,
    bool install = false,
    LastRunStore? reportStore,
  }) {
    final runtime = LogSpyRuntime._(
      config,
      httpClient: httpClient,
      channelFactory: channelFactory,
      roomMemory: roomMemory,
      reportStore: reportStore,
    );
    if (activate) _instance = runtime;
    if (install) runtime._install();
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
  LogSpyRemoteSettings _remoteSettings = LogSpyRemoteSettings.none;
  // As published, without the draft that may be on top of it.
  LogSpyRemoteSettings _published = LogSpyRemoteSettings.none;
  LogSpyRemoteSettings? _draft;
  Timer? _draftTimer;

  // Fetches are numbered, so that a slow one cannot undo a later one.
  int _asked = 0;
  int _answered = 0;
  Timer? _reloadTimer;
  Timer? _reloadPause;
  bool _reloadAgain = false;
  final math.Random _random = math.Random();

  /// How long a draft of `/settings try` stays.
  static const Duration tryFor = Duration(minutes: 60);

  /// Most time before the settings are read again after the server announced
  /// a change, and the least time between two such reads.
  static const Duration reloadSpread = Duration(seconds: 2);
  DateTime? _policySince;

  /// The active remote settings fetched from the server or cache.
  LogSpyRemoteSettings get remoteSettings => _remoteSettings;

  /// The active privacy policy version from settings or legacy privacy-policy.
  int get effectivePolicyVersion => math.max(_policy.version, _remoteSettings.version);

  /// Whether remote control commands are allowed.
  bool get remoteControl => _remoteSettings.effectiveRemoteControl(config.remoteControl);

  /// The effective tracking mode (`always` or `on-demand`). The server cannot
  /// turn an on-demand app into one that captures from the start.
  LogSpyTracking get effectiveTracking => config.tracking == LogSpyTracking.onDemand
      ? LogSpyTracking.onDemand
      : _remoteSettings.tracking.mode ?? config.tracking;

  /// Whether the end of the recording is kept on the device now.
  bool get keepLastRun => _remoteSettings.tracking.keepLastRun ?? config.keepLastRun;

  /// The effective display time zone for on-device UI and exports.
  LogSpyTimeZone get timeZone => _remoteSettings.effectiveTimeZone(config.timeZone);

  /// Whether the floating button should be shown.
  bool get showFloatingButton =>
      _remoteSettings.effectiveShowButton(config.showFloatingButton, look.showButton);

  /// Human-readable summary of the active remote settings and overrides.
  String get settingsSummary {
    final s = _remoteSettings;
    final lines = <String>[
      'Settings: v${s.version}',
      if (trying) 'Trying a draft on top of them.',
      'Privacy: v$effectivePolicyVersion',
    ];
    final overrides = <String>[
      if (s.privacy.headers.isNotEmpty) 'privacy.headers (${s.privacy.headers.length})',
      if (s.privacy.keys.isNotEmpty) 'privacy.keys (${s.privacy.keys.length})',
      if (s.privacy.patterns.isNotEmpty) 'privacy.patterns (${s.privacy.patterns.length})',
      if (s.privacy.maxBodyBytes != null) 'privacy.maxBodyBytes=${s.privacy.maxBodyBytes}',
      if (s.privacy.bodyPreviewBytes != null)
        'privacy.bodyPreviewBytes=${s.privacy.bodyPreviewBytes}',
      if (s.privacy.urlLimits.isNotEmpty) 'privacy.urlLimits (${s.privacy.urlLimits.length})',
      if (s.capture.print != null) 'capture.print=${s.capture.print}',
      if (s.capture.debugPrint != null) 'capture.debugPrint=${s.capture.debugPrint}',
      if (s.capture.errors != null) 'capture.errors=${s.capture.errors}',
      if (s.capture.network != null) 'capture.network=${s.capture.network}',
      if (s.capture.ioHttpClient != null) 'capture.ioHttpClient=${s.capture.ioHttpClient}',
      if (s.capture.routes != null) 'capture.routes=${s.capture.routes}',
      if (s.capture.storage != null) 'capture.storage=${s.capture.storage}',
      if (s.capture.ignoreUrls.isNotEmpty) 'capture.ignoreUrls (${s.capture.ignoreUrls.length})',
      if (s.tracking.mode != null)
        'tracking.mode=${s.tracking.mode == LogSpyTracking.onDemand ? 'on-demand' : 'always'}',
      if (s.tracking.keepLastRun != null) 'tracking.keepLastRun=${s.tracking.keepLastRun}',
      if (s.tracking.remoteControl != null) 'tracking.remoteControl=${s.tracking.remoteControl}',
      if (s.tracking.timeZone != null)
        'tracking.timeZone=${s.tracking.timeZone!.isLocal ? 'local' : s.tracking.timeZone!.label}',
      if (s.tracking.title != null) 'tracking.title=${s.tracking.title}',
      if (s.ui.showButton != null) 'ui.showButton=${s.ui.showButton}',
      if (s.ui.title != null) 'ui.title=${s.ui.title}',
      if (s.ui.followAppTheme != null) 'ui.followAppTheme=${s.ui.followAppTheme}',
      if (s.ui.openWithTwoFingerHold != null)
        'ui.openWithTwoFingerHold=${s.ui.openWithTwoFingerHold}',
      if (s.ui.buttonLabel != null) 'ui.button.label=${s.ui.buttonLabel}',
      if (s.ui.buttonSize != null) 'ui.button.size=${s.ui.buttonSize}',
      if (s.ui.buttonIdleOpacity != null) 'ui.button.idleOpacity=${s.ui.buttonIdleOpacity}',
      if (s.ui.buttonAlignment != null) 'ui.button.alignment',
      if (s.ui.tabs != null) 'ui.tabs (${s.ui.tabs!.length})',
      if (s.ui.hiddenMenuItems.isNotEmpty) 'ui.hiddenMenuItems (${s.ui.hiddenMenuItems.length})',
      if (s.theme.preset != null) 'theme.preset=${s.theme.preset}',
      if (s.theme.accent != null) 'theme.accent',
      if (s.theme.radius != null) 'theme.radius=${s.theme.radius}',
      if (s.theme.fontFamily != null) 'theme.fontFamily=${s.theme.fontFamily}',
      if (s.theme.monoFontFamily != null) 'theme.monoFontFamily=${s.theme.monoFontFamily}',
      if (s.theme.colors.isNotEmpty) 'theme.colors (${s.theme.colors.length})',
      if (s.reports.errors != null) 'reports.errors=${s.reports.errors}',
      if (s.reports.requests != null) 'reports.requests=${s.reports.requests}',
      if (s.reports.autoScreenshot != null)
        'reports.autoScreenshot=${s.reports.autoScreenshot}',
      if (s.reports.breadcrumbs != null) 'reports.breadcrumbs=${s.reports.breadcrumbs}',
      if (s.strings.textDirection != null) 'strings.textDirection=${s.strings.textDirection!.name}',
      if (s.strings.overrides.isNotEmpty) 'strings.overrides (${s.strings.overrides.length})',
      if (s.strings.terms.isNotEmpty) 'strings.terms (${s.strings.terms.length})',
    ];
    lines.add(overrides.isEmpty ? 'Overrides: none' : 'Overrides: ${overrides.join(', ')}');
    if (s.ignored.isNotEmpty) lines.add('Not valid, left out: ${s.ignored.join(', ')}');
    return lines.join('\n');
  }

  /// The capture settings that count now: the app's own merged with the
  /// server's privacy policy and remote settings.
  LogSpyCapture get capture => scrubber.capture;

  /// The rules of [capture].
  LogSpyScrubber get scrubber =>
      _scrubber ??= LogSpyScrubber(_remoteSettings.applyToCapture(_policy.applyTo(config.capture)));
  LogSpyScrubber? _scrubber;

  /// Reads cached remote settings from SharedPreferences. Never throws.
  @visibleForTesting
  Future<void> loadCachedSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance().timeout(const Duration(seconds: 3));
      final raw = prefs.getString(LogSpyRemoteSettings.prefsKey);
      if (raw == null || raw.isEmpty) return;
      final parsed = LogSpyRemoteSettings.fromJson(jsonDecode(raw));
      if (parsed != null) safely(() => _applySettings(parsed, allowHold: true));
    } catch (_) {}
  }

  Future<void> _saveSettingsCache(LogSpyRemoteSettings settings) async {
    try {
      final prefs = await SharedPreferences.getInstance().timeout(const Duration(seconds: 3));
      await prefs.setString(LogSpyRemoteSettings.prefsKey, jsonEncode(settings.toJson()));
    } catch (_) {}
  }

  /// Fetches `/api/v1/settings?project=<project>`, caches it on success, and
  /// falls back to `/api/v1/privacy-policy` when the server does not return
  /// valid settings (for example 404 on older servers). Never throws.
  Future<void> refreshSettings() async {
    final asked = ++_asked;
    final settings = await LogSpyRemoteSettings.fetch(
      _http,
      endpoints.settings(project: config.project),
      ingestKey: config.ingestKey,
    );
    if (_disposed) return;
    if (settings != null) {
      if (asked < _answered) return;
      _answered = asked;
      safely(() => applySettings(settings));
      await _saveSettingsCache(settings);
      return;
    }
    await refreshPolicy();
  }

  /// Applies [settings] in place of the previous remote settings.
  @visibleForTesting
  void applySettings(LogSpyRemoteSettings settings) => _applySettings(settings, allowHold: false);

  void _onSettingsChanged() => safely(() {
        if (_disposed || _reloadTimer != null) return;
        if (_reloadPause != null) {
          _reloadAgain = true;
          return;
        }
        final wait = _random.nextInt(reloadSpread.inMilliseconds);
        _reloadTimer = Timer(Duration(milliseconds: wait), () {
          _reloadTimer = null;
          _reloadPause = Timer(reloadSpread, () {
            _reloadPause = null;
            if (!_reloadAgain) return;
            _reloadAgain = false;
            _onSettingsChanged();
          });
          unawaited(refreshSettings().catchError((Object _) {}));
        });
      });

  void _applySettings(LogSpyRemoteSettings settings, {required bool allowHold}) {
    if (settings.sameAs(_published)) return;
    _published = settings;
    if (settings.ignored.isNotEmpty) {
      diagnostics.warn('Settings from the server, left out: ${settings.ignored.join(', ')}');
    }
    // A valid /api/v1/settings response supersedes legacy /api/v1/privacy-policy.
    _policy = LogSpyPolicy.none;
    _scrubber = null;
    if (!mayTry) {
      _draftTimer?.cancel();
      _draft = null;
    }
    _use(allowHold: allowHold);
  }

  /// Whether a draft of `/settings try` is on top of the published settings.
  bool get trying => _draft != null;

  /// Whether a panel may try a draft. The published settings decide, so that a
  /// draft cannot take away the way to end it.
  bool get mayTry => _published.effectiveRemoteControl(config.remoteControl);

  /// Puts [draft] on top of the published settings, in memory only, for
  /// [tryFor]. It restricts and decides as published settings do.
  void tryDraft(LogSpyRemoteSettings draft) {
    _draft = draft;
    _draftTimer?.cancel();
    _draftTimer = Timer(tryFor, () => safely(stopTrying));
    _use(allowHold: false);
  }

  /// Goes back to the published settings.
  void stopTrying() {
    _draftTimer?.cancel();
    _draftTimer = null;
    if (_draft == null) return;
    _draft = null;
    _use(allowHold: false);
  }

  void _use({required bool allowHold}) {
    final draft = _draft;
    final settings = draft == null ? _published : _published.overlaid(draft);
    // The tag may say something new also when the settings do not.
    changed();
    if (settings.sameAs(_remoteSettings)) return;
    final previous = _remoteSettings;
    final mode = effectiveTracking;
    final before = capture;
    _remoteSettings = settings;
    _scrubber = null;
    _effectiveLook = null;
    _applyTrackingMode(mode, allowHold: allowHold);
    final now = capture;
    _syncHooks();
    socket.retitle(_title);
    if (!now.routes) currentRoute = '';
    // The panel shows a tab for each plugin.
    if ((now.network != before.network || now.storage != before.storage) && socket.hasDebugger) {
      _sendClientInfo();
    }
    if (settings.privacy.hides) {
      _policySince = DateTime.now();
      final rules = scrubber;
      socket.rewrite(rules.wire);
      recorder.rewrite(rules.wire);
      lastRun?.rewrite(rules.wire);
      safely(reporter.rewrite);
    }
    safely(reporter.settingsChanged);
    if (!settings.lookSameAs(previous)) {
      scheduleMicrotask(() => safely((lookChanges as _Changes).notify));
    }
  }

  // The tester's choice, made now or saved on the device, wins over app and
  // server. While events are held, [loadTracking] decides.
  void _applyTrackingMode(LogSpyTracking previous, {required bool allowHold}) {
    final next = effectiveTracking;
    if (next == previous || _manualTracking || _savedChoice != null || _holding) return;
    // At the start-up, the choice that is saved is not read yet.
    if (next == LogSpyTracking.onDemand && allowHold) {
      _holding = true;
      tracking.value = false;
    } else {
      safely(() => _turn(next == LogSpyTracking.always));
    }
    // The server has a mode only now: a choice saved earlier still wins.
    if (_trackingLoaded && !_savedRead) unawaited(loadTracking());
  }

  void _turn(bool on) {
    if (on == tracking.value) return;
    if (!on) {
      // What was printed before this moment still counts.
      safely(console.flush);
      recorder.stop();
    }
    tracking.value = on;
    changed();
  }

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
    safely(reporter.rewrite);
  }

  /// The connection to the server.
  late final LogSpySocket socket;

  /// Network capture.
  late final NetworkRecorder network;

  /// Console capture.
  late final ConsoleCapture console;

  /// Recording buffer and upload.
  late final LogSpyRecorder recorder;

  /// Reports of errors and failed requests to the server.
  late final LogSpyReporter reporter;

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
  bool _manualTracking = false;
  bool? _savedChoice;
  // Whether [loadTracking] has run, and whether it had a reason to read the
  // saved choice.
  bool _trackingLoaded = false;
  bool _savedRead = false;

  /// Most messages held back while the cached server settings are read.
  static const int maxEarly = 1000;

  // What would leave the device, until the cached server settings are known:
  // they can turn a channel off.
  ListQueue<(bool Function(), void Function())>? _early;
  bool _installed = false;
  final ListQueue<void Function()> _held = ListQueue();
  final Set<LogSpyNetworkEntry> _heldRequests = Set.identity();

  /// Whether capture points should collect: not paused, and tracked or not
  /// yet known to be untracked.
  bool get accepting => !paused && (tracking.value || _holding);

  // Whether the panel may read the app's storage now.
  bool get _sharesStorage => capture.storage && tracking.value && !paused;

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
  LogSpyUi get look => _effectiveLook ??= _remoteSettings.applyToUi(
        _look ?? config.ui ?? const LogSpyUi(),
        configTheme: config.theme,
      );
  LogSpyUi? _look;
  LogSpyUi? _effectiveLook;

  /// Notifies the on-device UI after [look] changes, later in the same tick.
  final ChangeNotifier lookChanges = _Changes();

  /// Failures of app-supplied UI code already written to [diagnostics].
  final Set<String> reportedUiErrors = {};

  /// Replaces [look].
  void setUi(LogSpyUi ui) {
    _look = ui;
    _effectiveLook = null;
    reportedUiErrors.clear();
    scheduleMicrotask(() => safely((lookChanges as _Changes).notify));
  }

  /// Asks the viewer to open. The overlay listens.
  final ValueNotifier<int> openViewerRequests = ValueNotifier(0);

  ErrorHooks? _errorHooks;
  AppLifecycleListener? _lifecycle;
  bool _started = false;
  bool _disposed = false;
  Timer? _readyTimer;

  String get _deviceName => buildDeviceName(system);

  void _install() {
    _installed = true;
    _early = ListQueue();
    safely(() {
      lastRun = LastRunKeeper(
        this,
        createLastRunStore(config.project),
        keep: keepLastRun,
      );
    });
    _syncHooks();
    _waitForBinding();
  }

  // Installs and removes hooks as the merged rules say. A hook that another
  // package has wrapped stays, and records nothing while it is off.
  void _syncHooks() {
    if (!_installed || _disposed) return;
    final rules = capture;
    safely(() {
      if (rules.errors) {
        _errorHooks ??= ErrorHooks.install(this);
      } else if (_errorHooks?.isTop ?? false) {
        _errorHooks?.uninstall();
        _errorHooks = null;
      }
    });
    safely(() {
      // Also while capture.debugPrint is off: see [ConsoleCapture].
      if (!console.debugPrintInstalled) console.installDebugPrint();
    });
    safely(() => syncIoHttpCapture(this, on: rules.network && rules.ioHttpClient));
    safely(() {
      final keeper = lastRun;
      if (keeper == null) return;
      recorder.onItem = keepLastRun ? keeper.add : null;
      keeper.keep = keepLastRun;
    });
  }

  void _outbound(bool Function() wanted, void Function() send) {
    final early = _early;
    if (early == null) return send();
    early.add((wanted, send));
    if (early.length > maxEarly) early.removeFirst();
  }

  void _sendEarly() {
    final early = _early;
    _early = null;
    for (final (wanted, send) in early ?? const <(bool Function(), void Function())>[]) {
      safely(() {
        if (wanted()) send();
      });
    }
  }

  bool _wants(LogSpySource source) => switch (source) {
        LogSpySource.print => capture.print,
        LogSpySource.debugPrint => capture.debugPrint,
        LogSpySource.flutterError || LogSpySource.uncaughtError => capture.errors,
        _ => true,
      };

  void _uninstall() {
    _disposed = true;
    performance.dispose();
    _readyTimer?.cancel();
    _draftTimer?.cancel();
    _reloadTimer?.cancel();
    _reloadPause?.cancel();
    _held.clear();
    _heldRequests.clear();
    _early = null;
    safely(() {
      _errorHooks?.uninstall();
      console.uninstallDebugPrint();
      uninstallIoHttpCapture();
      _lifecycle?.dispose();
      lastRun?.dispose();
      reporter.dispose();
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
      if (_disposed) return;
      await loadCachedSettings();
      if (_disposed) return;
      unawaited(reporter.load());
      _sendEarly();
      await loadTracking();
      if (_disposed) return;
      system = await SystemSnapshot.collect().timeout(
        const Duration(seconds: 3),
        onTimeout: SystemSnapshot.fallback,
      );
    } catch (_) {
      system = SystemSnapshot.fallback();
    }
    _sendEarly();
    final appName = system?.sections['App']?['Name']?.trim();
    if (appName != null && appName.isNotEmpty) _appName = appName;
    socket.retitle(_title);
    // Not awaited: connecting does not wait for the disk.
    unawaited(lastRun?.start());
    recordSystem();
    socket.start(_deviceName);
    safely(() {
      _lifecycle = AppLifecycleListener(
        onResume: () {
          socket.retryNow();
          recordSystem();
        },
        onHide: () => safely(reporter.background),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _checkHooks();
        Timer(const Duration(seconds: 5), _checkHooks);
      });
    });
  }

  /// Puts the device facts, as they are now, in the place of those the
  /// recording has.
  void recordSystem() => safely(() {
        final now = system?.refreshed();
        if (now != null) recorder.add('system', now.toWire(_deviceName));
      });

  // Another package may have replaced a hook since it was installed.
  void _checkHooks() {
    if (_disposed) return;
    _errorHooks?.check();
    if (_errorHooks == null) safely(console.rehookDebugPrint);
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
      _manualTracking = true;
      final remember = effectiveTracking == LogSpyTracking.onDemand || _savedChoice != null;
      if (remember) {
        _choseTracking = true;
        _savedChoice = on;
      }
      if (_holding) {
        _settle(on);
      } else {
        _turn(on);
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

  /// In on-demand mode, or once the server sets a mode, reads the saved
  /// choice, then replays or drops the held events. A choice
  /// made meanwhile wins and is saved.
  @visibleForTesting
  Future<void> loadTracking() async {
    _trackingLoaded = true;
    if (_choseTracking) return _saveTracking();
    if (_manualTracking) return;
    // An app that captures from the start, with no mode from the server, has
    // no choice to make.
    if (effectiveTracking == LogSpyTracking.always && _remoteSettings.tracking.mode == null) {
      return;
    }
    _savedRead = true;
    bool? saved;
    try {
      final prefs = await SharedPreferences.getInstance().timeout(const Duration(seconds: 3));
      saved = prefs.getBool(trackingKey);
    } catch (_) {}
    if (_choseTracking || _manualTracking) return;
    _savedChoice = saved;
    if (_holding) {
      safely(() => _settle(saved ?? effectiveTracking == LogSpyTracking.always));
    } else if (saved != null) {
      safely(() => _turn(saved!));
    }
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
    final control = remoteControl;
    return {
      if (control) 'tracking': tracking.value ? 'on' : 'off',
      if (control && started != null) 'recording': '${started.millisecondsSinceEpoch}',
      if (_userId != null) 'user': scrubber.patterns(_userId!),
      if (_traits.isNotEmpty)
        'traits': jsonEncode({for (final e in _traits.entries) e.key: scrubber.patterns(e.value)}),
      'privacy': '$effectivePolicyVersion',
      'settings': '${_remoteSettings.version}${trying ? '+try' : ''}',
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
    String? errorType,
    String? sourceName,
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
        sourceName: sourceName,
        tag: safeTag,
        stackTrace: stack,
      );
      _inOrder(() {
        store.addLog(entry);
        final early = _early != null;
        _outbound(() => _wants(source), () {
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
          // Held back while rules arrived: it was written under the old ones.
          final out = early && _policySince != null
              ? scrubber.wire(message)! as Map<String, Object?>
              : message;
          socket.broadcast(out, important: level == LogSpyLevel.error);
          if (_records || store.keeps(entry)) {
            recorder.add('console', out['data'], time: writtenAt);
          }
          safely(() => reporter.log(
                entry,
                type: errorType ?? parts.map(_thrownType).nonNulls.firstOrNull,
                route: route,
              ));
        });
      });
    });
  }

  static String? _thrownType(Object? part) =>
      part is Error || part is Exception ? errorTypeOf(part) : null;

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
    final taken = data ?? entry.toWire();
    final finished = done ?? entry.isDone;
    final early = _early != null;
    _outbound(
      () => capture.network && (entry.source != 'io' || capture.ioHttpClient),
      () {
        // Started before the server's rules were known.
        final stale = _policySince != null && (early || entry.startTime.isBefore(_policySince!));
        final out = stale ? scrubber.wire(taken)! as Map<String, Object?> : taken;
        socket.broadcast(makeMessage('network', out));
        if (finished && (_records || store.settings.keepLogs)) {
          recorder.add('network', out, time: entry.endTime);
        }
        if (finished) safely(() => reporter.request(entry, route: currentRoute));
      },
    );
  }

  /// Records a navigation step, with the [page] that is on top after it when
  /// that is known. The panel reads the step from a console marker.
  void emitRoute(LogSpyRouteEntry entry, {String? page}) {
    if (!capture.routes) {
      currentRoute = '';
      return;
    }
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
        final early = _early != null;
        _outbound(() => capture.routes, () {
          final marker = makeMessage('console', {
            'logType': 'debug',
            // Its fields were scrubbed one by one, so no pattern eats into the
            // next.
            'logs': [atoms.encode(safe.toMarker(), raw: true)],
            'time': safe.time.millisecondsSinceEpoch,
            'url': route,
          });
          final out = early && _policySince != null
              ? scrubber.wire(marker)! as Map<String, Object?>
              : marker;
          socket.broadcast(out, important: true);
          if (_records || store.settings.keepLogs) {
            recorder.add('console', out['data'], time: entry.time);
          }
          safely(() => reporter.step(safe));
        });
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
          if (capture.network) 'NetworkPlugin',
          'SystemPlugin',
          if (capture.storage) 'StoragePlugin',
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
