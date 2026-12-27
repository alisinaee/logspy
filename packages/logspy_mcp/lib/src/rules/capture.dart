// GENERATED CODE. DO NOT EDIT BY HAND.
// Copied by tool/gen_settings.dart from packages/logspy/lib/src/rules/capture.dart.
// Formatted here at 80 columns.
// ignore_for_file: curly_braces_in_flow_control_structures

/// What LOGSPY records. Pure Dart, so the server's Lab runs the same rules.
library;

import 'package:meta/meta.dart';

import 'patterns.dart';
import 'redact_body.dart';

export 'patterns.dart' show LogSpyPattern;
export 'redact_body.dart' show LogSpyRedactor;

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
    this.sharedPreferencesAsync = false,
    this.performance = false,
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
    'x-logspy-key',
  };

  /// Capture `print` calls. Needs [LogSpy.run] or [LogSpy.zoneSpecification].
  final bool print;

  /// Capture `debugPrint`, which the Flutter framework also uses. When false its
  /// text is not recorded at all, not even as a `print` line, and still shows in
  /// the normal console.
  final bool debugPrint;

  /// Capture `FlutterError.onError` and `PlatformDispatcher.onError`. When false
  /// no error entries are recorded. What the app or Flutter prints about an
  /// error is console output and follows [print] and [debugPrint].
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

  /// Also read `SharedPreferencesAsync` values when storage is inspected.
  /// Off by default because apps that never use `SharedPreferencesAsync` do
  /// not need the extra platform channel call.
  final bool sharedPreferencesAsync;

  /// Record frame timings, jank spikes, startup milestones, and native RSS
  /// memory via `/perf` and `LogSpy.markStartup`. Off by default.
  final bool performance;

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
