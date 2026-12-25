import 'package:flutter/widgets.dart';

import '../format/patterns.dart';
import '../format/redact_body.dart';
import '../ui/customization.dart';
import '../ui/theme.dart';

export '../format/patterns.dart' show LogSpyPattern;
export '../format/redact_body.dart' show LogSpyRedactor;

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

/// What LOGSPY records.
@immutable
class LogSpyCapture {
  /// Creates capture settings. Every switch is on by default.
  const LogSpyCapture({
    this.print = true,
    this.debugPrint = true,
    this.errors = true,
    this.network = true,
    this.ioHttpClient = true,
    this.routes = true,
    this.storage = true,
    this.redactHeaders = defaultRedactedHeaders,
    this.maxBodyBytes = 2 * 1024 * 1024,
    this.ignoreUrls = const [],
    this.redactBodyKeys = defaultRedactedBodyKeys,
    this.redactQueryParams = defaultRedactedQueryParams,
    this.redactor,
    this.redactPatterns = defaultRedactPatterns,
    this.consoleRedactor,
    this.bodyPreviewBytes = 200 * 1024,
    this.urlLimits = const {},
  });

  /// The text patterns that are on by default. [LogSpyPattern.phone] and
  /// [LogSpyPattern.iranNationalId] are not among them.
  static const Set<LogSpyPattern> defaultRedactPatterns = {
    LogSpyPattern.jwt,
    LogSpyPattern.authScheme,
    LogSpyPattern.namedValue,
    LogSpyPattern.urlUserinfo,
    LogSpyPattern.card,
  };

  /// Body fields whose values are replaced by `<redacted>` by default. Case,
  /// `_` and `-` do not count: `access_token` is also `accessToken`.
  static const Set<String> defaultRedactedBodyKeys = {
    'password',
    'passwd',
    'pwd',
    'new_password',
    'old_password',
    'current_password',
    'confirm_password',
    'secret',
    'client_secret',
    'client_assertion',
    'private_key',
    'authorization',
    'cookie',
    'set_cookie',
    'jwt',
    'bearer_token',
    'access_token',
    'refresh_token',
    'id_token',
    'auth_token',
    'session_id',
    'session_token',
    'csrf_token',
    'xsrf_token',
    'token',
    'api_key',
    'apikey',
    'otp',
    'pin',
    'cvv',
    'cvv2',
  };

  /// URL query parameters whose values are replaced by default.
  static const Set<String> defaultRedactedQueryParams = defaultRedactedBodyKeys;

  /// Headers whose values are replaced by `<redacted>` before leaving the
  /// device. Names are compared case-insensitively.
  static const Set<String> defaultRedactedHeaders = {
    'authorization',
    'proxy-authorization',
    'cookie',
    'set-cookie',
    'x-api-key',
    'x-auth-token',
    'x-access-token',
    'x-csrf-token',
    'x-xsrf-token',
    'x-session-token',
    'x-session-id',
  };

  /// Capture `print` calls. Needs [LogSpy.run] or [LogSpy.zoneSpecification].
  final bool print;

  /// Capture `debugPrint`, which the Flutter framework also uses.
  final bool debugPrint;

  /// Capture `FlutterError.onError` and `PlatformDispatcher.onError`.
  final bool errors;

  /// Capture network calls made through LOGSPY's wrappers and add-ons.
  final bool network;

  /// On Android, iOS and desktop, also capture every `dart:io` `HttpClient`
  /// through `HttpOverrides`. This covers `package:http`, Dio's default
  /// adapter and `Image.network`. Has no effect on web.
  final bool ioHttpClient;

  /// Record navigation from [LogSpy.navigatorObserver].
  final bool routes;

  /// Answer the panel's storage requests with SharedPreferences values.
  final bool storage;

  /// Header names to redact. Compared case-insensitively.
  final Set<String> redactHeaders;

  /// A request, response or WebSocket text body up to this many bytes is kept
  /// whole. Of a larger text body only the start is kept, see
  /// [bodyPreviewBytes]; of a larger binary or media body only a note. LOGSPY
  /// never holds more than this of a body that is still arriving.
  final int maxBodyBytes;

  /// How much of a text body over [maxBodyBytes] is kept, after secrets are
  /// hidden. 0 keeps a note only.
  final int bodyPreviewBytes;

  /// A limit of its own for some URLs: a part of the URL and the most bytes of
  /// its bodies. The first part that the URL contains counts, in place of
  /// [maxBodyBytes]; 0 keeps no bodies of it.
  final Map<String, int> urlLimits;

  /// Secrets to find by their shape in every text LOGSPY keeps or sends:
  /// console lines, errors, bodies, headers, URLs and stored values. An empty
  /// set turns them off; the secret names still count.
  final Set<LogSpyPattern> redactPatterns;

  /// Runs last on every console text: lines, the strings in `data`, tags and
  /// stack traces. Return the text to record, or null to keep it as it is. If
  /// it throws, `<redacted>` is recorded instead.
  final String? Function(String text)? consoleRedactor;

  /// Requests whose URL contains any of these strings are ignored.
  final List<String> ignoreUrls;

  /// Field names whose values are replaced by `<redacted>` in the recorded
  /// copy of request and response bodies and WebSocket text messages.
  /// Case, `_` and `-` do not count. An empty set turns this off.
  ///
  /// It covers JSON at any depth, form-encoded bodies and multipart text
  /// fields, and the same names in maps and objects you log. In other text they
  /// are found by [LogSpyPattern.namedValue].
  ///
  /// Stored values with one of these names are hidden too.
  final Set<String> redactBodyKeys;

  /// URL query and fragment parameters whose values are replaced by
  /// `<redacted>` in the recorded URL, in URLs inside headers such as
  /// `Referer`, and in error messages. Case, `_` and `-` do not count. An empty
  /// set turns this off. A URL nested inside another parameter is not looked
  /// into.
  final Set<String> redactQueryParams;

  /// Runs last on every recorded body and WebSocket text message, with the
  /// redacted URL. Return the text to record, or null to keep it as it is. If
  /// it throws, `<redacted>` is recorded instead.
  final LogSpyRedactor? redactor;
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

/// Everything LOGSPY needs to connect.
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
    this.title,
    this.timeZone = LogSpyTimeZone.local,
    this.theme,
    this.capture = const LogSpyCapture(),
    this.showFloatingButton = true,
    this.keepLastRun = false,
    this.tracking = LogSpyTracking.always,
    this.remoteControl = true,
    this.ui,
  });

  /// Reads `LOGSPY_ENABLED`, `LOGSPY_SERVER`, `LOGSPY_PROJECT`, `LOGSPY_SSL`,
  /// `LOGSPY_SECRET`, `LOGSPY_TITLE`, `LOGSPY_TRACKING` and
  /// `LOGSPY_KEEP_LAST_RUN` from `--dart-define`. `LOGSPY_TRACKING=on-demand`
  /// (or `onDemand`) gives [LogSpyTracking.onDemand].
  ///
  /// LOGSPY stays off unless `LOGSPY_ENABLED=true` and `LOGSPY_SERVER` is set.
  factory LogSpyConfig.fromEnvironment({
    LogSpyTimeZone timeZone = LogSpyTimeZone.local,
    LogSpyTheme? theme,
    LogSpyCapture capture = const LogSpyCapture(),
    bool keepLastRun = false,
    bool remoteControl = true,
    LogSpyUi? ui,
  }) {
    const enabled = bool.fromEnvironment('LOGSPY_ENABLED');
    const server = String.fromEnvironment('LOGSPY_SERVER');
    const project = String.fromEnvironment('LOGSPY_PROJECT');
    const ssl = String.fromEnvironment('LOGSPY_SSL');
    const secret = String.fromEnvironment('LOGSPY_SECRET');
    const title = String.fromEnvironment('LOGSPY_TITLE');
    const tracking = String.fromEnvironment('LOGSPY_TRACKING');
    return LogSpyConfig(
      enabled: enabled && server != '',
      server: server,
      project: project == '' ? 'default' : project,
      ssl: ssl == '' ? null : ssl == 'true',
      secret: secret == '' ? null : secret,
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
    );
  }

  /// A config that keeps LOGSPY off.
  static const LogSpyConfig disabled = LogSpyConfig(enabled: false, server: '');

  /// Master switch. When false LOGSPY adds no hooks, socket or widgets.
  final bool enabled;

  /// Server address, `host[:port][/path]`, for example `192.168.1.4:6752`,
  /// `logspy.example.com` or `example.com/logspy` for a server behind a path
  /// prefix. A scheme is removed; `https://` or `wss://` turns TLS on when
  /// [ssl] is null.
  final String server;

  /// Groups devices in the panel's room list.
  final String project;

  /// Use `https`/`wss`. When null: true when [server] starts with `https://`
  /// or `wss://`, or on a web page served over https; false elsewhere.
  final bool? ssl;

  /// Room secret. When set, the panel asks for it before opening the device.
  final String? secret;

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

  /// Whether this config can connect.
  bool get canConnect => enabled && server.trim().isNotEmpty;

  /// A copy with some fields replaced.
  LogSpyConfig copyWith({
    bool? enabled,
    String? server,
    String? project,
    bool? ssl,
    String? secret,
    String? title,
    LogSpyTimeZone? timeZone,
    LogSpyTheme? theme,
    LogSpyCapture? capture,
    bool? showFloatingButton,
    bool? keepLastRun,
    LogSpyTracking? tracking,
    bool? remoteControl,
    LogSpyUi? ui,
  }) {
    return LogSpyConfig(
      enabled: enabled ?? this.enabled,
      server: server ?? this.server,
      project: project ?? this.project,
      ssl: ssl ?? this.ssl,
      secret: secret ?? this.secret,
      title: title ?? this.title,
      timeZone: timeZone ?? this.timeZone,
      theme: theme ?? this.theme,
      capture: capture ?? this.capture,
      showFloatingButton: showFloatingButton ?? this.showFloatingButton,
      keepLastRun: keepLastRun ?? this.keepLastRun,
      tracking: tracking ?? this.tracking,
      remoteControl: remoteControl ?? this.remoteControl,
      ui: ui ?? this.ui,
    );
  }
}

/// Signature of [MaterialApp.builder] and [WidgetsApp.builder].
typedef LogSpyBuilder = Widget Function(BuildContext context, Widget? child);
