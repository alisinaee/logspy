import 'package:flutter/widgets.dart';

import '../rules/capture.dart';
import '../ui/customization.dart';
import '../ui/theme.dart';

export '../rules/capture.dart' show LogSpyCapture, LogSpyPattern, LogSpyRedactor;

/// How serious a log line is. Matches the panel's console levels.
enum LogSpyLevel {
  /// Fine detail, hidden by default in most views.
  debug,

  /// Normal output, the level of `print` and `debugPrint`.
  log,

  /// Useful facts about what the app is doing.
  info,

  /// Something looks wrong but the app goes on.
  warn,

  /// Something failed.
  error;

  /// The level name the LOGSPY panel expects in `logType`.
  String get wireName => name;
}

/// The time zone LOGSPY uses for times shown on the device.
///
/// The panel always shows its own times; this only affects the on-device
/// viewer, file names and recordings.
@immutable
class LogSpyTimeZone {
  /// A fixed offset from UTC, with a short label such as `UTC+2`.
  const LogSpyTimeZone.fixed(this.offset, this.label) : _local = false;

  const LogSpyTimeZone._local()
      : offset = Duration.zero,
        label = '',
        _local = true;

  /// The device's own time zone. The default.
  static const LogSpyTimeZone local = LogSpyTimeZone._local();

  /// UTC.
  static const LogSpyTimeZone utc = LogSpyTimeZone.fixed(Duration.zero, 'UTC');

  /// Offset from UTC for fixed zones. Unused for [local].
  final Duration offset;

  /// Short label shown after times. Empty for [local].
  final String label;

  final bool _local;

  /// Whether this is the device's own zone.
  bool get isLocal => _local;

  /// [time] moved into this zone. The result's `isUtc` flag is meaningless
  /// for fixed zones; read its fields only.
  DateTime convert(DateTime time) => _local ? time.toLocal() : time.toUtc().add(offset);
}

/// When LOGSPY captures.
enum LogSpyTracking {
  /// Capture from the start. The default.
  always,

  /// Connect and be listed, but capture nothing until a tester turns tracking
  /// on from the panel or on the device. The choice is remembered on the
  /// device, so it survives a restart.
  onDemand,
}

/// Everything LOGSPY needs to start and connect.
///
/// Most apps use [LogSpyConfig.fromEnvironment], which reads `--dart-define`
/// flags, so turning LOGSPY on is a build flag rather than a code change.
@immutable
class LogSpyConfig {
  /// Creates a config. [server] is `host[:port]`, optionally with a scheme.
  const LogSpyConfig({
    required this.enabled,
    required this.server,
    this.project = 'default',
    this.ssl,
    this.secret,
    this.ingestKey,
    this.title,
    this.timeZone = LogSpyTimeZone.local,
    this.theme,
    this.capture = const LogSpyCapture(),
    this.showFloatingButton = true,
    this.keepLastRun = false,
    this.tracking = LogSpyTracking.always,
    this.remoteControl = true,
    this.ui,
    this.allowReports = true,
    this.allowScreenshot = false,
    this.allowNetworkMock = false,
    this.allowStorageEdit = false,
  });

  /// Reads `LOGSPY_ENABLED`, `LOGSPY_SERVER`, `LOGSPY_PROJECT`, `LOGSPY_SSL`,
  /// `LOGSPY_SECRET`, `LOGSPY_INGEST_KEY`, `LOGSPY_TITLE`, `LOGSPY_TRACKING`,
  /// `LOGSPY_KEEP_LAST_RUN`, `LOGSPY_ALLOW_SCREENSHOT`,
  /// `LOGSPY_ALLOW_NETWORK_MOCK` and `LOGSPY_ALLOW_STORAGE_EDIT` from
  /// `--dart-define`. `LOGSPY_TRACKING=on-demand` (or `onDemand`) gives
  /// [LogSpyTracking.onDemand].
  ///
  /// LOGSPY stays off unless `LOGSPY_ENABLED=true`. Without `LOGSPY_SERVER` it
  /// runs on this device only: the viewer works and nothing is sent.
  factory LogSpyConfig.fromEnvironment({
    LogSpyTimeZone timeZone = LogSpyTimeZone.local,
    LogSpyTheme? theme,
    LogSpyCapture capture = const LogSpyCapture(),
    bool keepLastRun = false,
    bool remoteControl = true,
    LogSpyUi? ui,
    bool allowReports = true,
    bool allowScreenshot = false,
    bool allowNetworkMock = false,
    bool allowStorageEdit = false,
  }) {
    const enabled = bool.fromEnvironment('LOGSPY_ENABLED');
    const server = String.fromEnvironment('LOGSPY_SERVER');
    const project = String.fromEnvironment('LOGSPY_PROJECT');
    const ssl = String.fromEnvironment('LOGSPY_SSL');
    const secret = String.fromEnvironment('LOGSPY_SECRET');
    const ingestKey = String.fromEnvironment('LOGSPY_INGEST_KEY');
    const title = String.fromEnvironment('LOGSPY_TITLE');
    const tracking = String.fromEnvironment('LOGSPY_TRACKING');
    return LogSpyConfig(
      enabled: enabled,
      server: server,
      project: project == '' ? 'default' : project,
      ssl: ssl == '' ? null : ssl == 'true',
      secret: secret == '' ? null : secret,
      ingestKey: ingestKey == '' ? null : ingestKey,
      title: title == '' ? null : title,
      timeZone: timeZone,
      theme: theme,
      capture: capture,
      keepLastRun: keepLastRun || const bool.fromEnvironment('LOGSPY_KEEP_LAST_RUN'),
      ui: ui,
      tracking: tracking == 'on-demand' || tracking == 'onDemand'
          ? LogSpyTracking.onDemand
          : LogSpyTracking.always,
      remoteControl: remoteControl,
      allowReports: allowReports,
      allowScreenshot: allowScreenshot || const bool.fromEnvironment('LOGSPY_ALLOW_SCREENSHOT'),
      allowNetworkMock: allowNetworkMock || const bool.fromEnvironment('LOGSPY_ALLOW_NETWORK_MOCK'),
      allowStorageEdit: allowStorageEdit || const bool.fromEnvironment('LOGSPY_ALLOW_STORAGE_EDIT'),
    );
  }

  /// A config that keeps LOGSPY off.
  static const LogSpyConfig disabled = LogSpyConfig(enabled: false, server: '');

  /// Master switch. When false LOGSPY adds no hooks, socket or widgets.
  final bool enabled;

  /// Server address, `host[:port][/path]`, for example `192.168.1.4:6752`,
  /// `logspy.example.com` or `example.com/logspy` for a server behind a path
  /// prefix. A scheme is removed; `https://` or `wss://` turns TLS on when
  /// [ssl] is null. Empty keeps everything on this device: the viewer works,
  /// and LOGSPY opens no connection.
  final String server;

  /// Groups devices in the panel's room list.
  final String project;

  /// Use `https`/`wss`. When null: true when [server] starts with `https://`
  /// or `wss://`, or on a web page served over https; false elsewhere.
  final bool? ssl;

  /// Room secret. When set, the panel asks for it before opening the device.
  final String? secret;

  /// Optional per-project or global key sent as `X-LogSpy-Key` when fetching
  /// remote settings and posting error/request reports.
  final String? ingestKey;

  /// Label in the panel's room list. Defaults to the app name.
  final String? title;

  /// Time zone for times shown on the device.
  final LogSpyTimeZone timeZone;

  /// Colours for the on-device UI. Defaults to the LOGSPY dark theme.
  final LogSpyTheme? theme;

  /// What to record.
  final LogSpyCapture capture;

  /// The look and behaviour of the on-device UI. Change it while the app runs
  /// with [LogSpy.setUi].
  final LogSpyUi? ui;

  /// Show the draggable LOGSPY button from [LogSpy.overlay].
  final bool showFloatingButton;

  /// Keep the end of the recording on the device, so it can be uploaded after
  /// a crash or restart; see `LogSpy.lastRun`. While false, anything kept by an
  /// earlier run is deleted.
  final bool keepLastRun;

  /// When to capture. See [LogSpyTracking].
  final LogSpyTracking tracking;

  /// Let the panel, the command line and AI agents turn tracking on and off,
  /// start recordings and run the app's actions on this device. When false
  /// they can only read.
  final bool remoteControl;

  /// Let the server store errors and failed requests of this app as reports.
  /// Reports stay off until an admin switches them on in the panel; when this
  /// is false, nothing is ever sent and the panel cannot turn it on.
  final bool allowReports;

  /// Allow capturing downscaled PNG screenshots of the app via
  /// `LogSpy.takeScreenshot()` or the `/screenshot` remote command. Off by
  /// default. Never captures while `LogSpy.pause()` is active.
  final bool allowScreenshot;

  /// Allow opt-in network mocking and fault injection via `LogSpy.addMockRule`
  /// or `/mock add`. Off by default so LOGSPY stays strictly read-only.
  final bool allowNetworkMock;

  /// Allow editing/deleting `SharedPreferences` keys via `/storage set|del`.
  /// Off by default; `logspy.*` internal keys are always protected.
  final bool allowStorageEdit;

  /// Whether this config can connect to a server. LOGSPY also runs without
  /// one, see [server].
  bool get canConnect => enabled && server.trim().isNotEmpty;

  /// A copy with some fields replaced.
  LogSpyConfig copyWith({
    bool? enabled,
    String? server,
    String? project,
    bool? ssl,
    String? secret,
    String? ingestKey,
    String? title,
    LogSpyTimeZone? timeZone,
    LogSpyTheme? theme,
    LogSpyCapture? capture,
    bool? showFloatingButton,
    bool? keepLastRun,
    LogSpyTracking? tracking,
    bool? remoteControl,
    LogSpyUi? ui,
    bool? allowReports,
    bool? allowScreenshot,
    bool? allowNetworkMock,
    bool? allowStorageEdit,
  }) {
    return LogSpyConfig(
      enabled: enabled ?? this.enabled,
      server: server ?? this.server,
      project: project ?? this.project,
      ssl: ssl ?? this.ssl,
      secret: secret ?? this.secret,
      ingestKey: ingestKey ?? this.ingestKey,
      title: title ?? this.title,
      timeZone: timeZone ?? this.timeZone,
      theme: theme ?? this.theme,
      capture: capture ?? this.capture,
      showFloatingButton: showFloatingButton ?? this.showFloatingButton,
      keepLastRun: keepLastRun ?? this.keepLastRun,
      tracking: tracking ?? this.tracking,
      remoteControl: remoteControl ?? this.remoteControl,
      ui: ui ?? this.ui,
      allowReports: allowReports ?? this.allowReports,
      allowScreenshot: allowScreenshot ?? this.allowScreenshot,
      allowNetworkMock: allowNetworkMock ?? this.allowNetworkMock,
      allowStorageEdit: allowStorageEdit ?? this.allowStorageEdit,
    );
  }
}

/// Signature of [MaterialApp.builder] and [WidgetsApp.builder].
typedef LogSpyBuilder = Widget Function(BuildContext context, Widget? child);
