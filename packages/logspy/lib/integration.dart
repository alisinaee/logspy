/// For packages that feed LOGSPY, such as `logspy_dio` and `logspy_talker`.
///
/// App code does not need this library.
library;

import 'src/capture/network/event_source.dart';
import 'src/capture/network/mock.dart';
import 'src/capture/network/recorder.dart';
import 'src/capture/storage.dart' as storage;
import 'src/core/config.dart';
import 'src/core/runtime.dart';
import 'src/model/entries.dart';

export 'src/capture/network/event_source.dart' show LogSpyEventSourceCall;
export 'src/capture/network/form_body.dart';
export 'src/capture/network/mock.dart' show LogSpyMockRule;
export 'src/capture/network/recorder.dart' show LogSpyNetworkCall;
export 'src/capture/storage.dart' show LogSpyStorageProvider;
export 'src/core/config.dart' show LogSpyLevel;

/// Entry points for add-on packages. Every member is safe to call when
/// LOGSPY is off; it then does nothing.
abstract final class LogSpyIntegration {
  /// Whether LOGSPY is running.
  static bool get isActive => LogSpyRuntime.instance != null;

  /// Starts recording a request. Returns null when LOGSPY is off or the
  /// request should not be recorded.
  ///
  /// [body] is text, bytes, a JSON value, or a [LogSpyFormBody] for a
  /// multipart form.
  ///
  /// Set [claimIo] when the request will go through `dart:io` afterwards
  /// (Dio's default adapter, `IOClient`), so the `dart:io` capture does not
  /// record it a second time.
  static LogSpyNetworkCall? startRequest({
    required String method,
    required Uri url,
    required String source,
    Iterable<MapEntry<String, String>> headers = const [],
    Object? body,
    bool claimIo = false,
  }) {
    final NetworkRecorder? recorder = LogSpyRuntime.instance?.network;
    return recorder?.start(
      method: method,
      url: url,
      source: source,
      headers: headers,
      body: body,
      claimIo: claimIo,
    );
  }

  /// Runs [send], during which the first `dart:io` request for [method] and
  /// [url] is not recorded again, including one made by async work that [send]
  /// starts. Nothing is left behind when no such request is made. For add-ons
  /// that cannot set `claimIo` on [startRequest], such as one that records
  /// under another method or URL than the one sent.
  ///
  /// When the request only starts once a stream is listened to, [send] must
  /// include the call to `listen`. When LOGSPY is off this is just `send()`.
  static T claimDuring<T>(String method, Uri url, T Function() send) {
    final recorder = LogSpyRuntime.instance?.network;
    return recorder == null ? send() : recorder.claimDuring(method, url, send);
  }

  /// Starts recording an SSE (`EventSource`) stream. Returns null when LOGSPY
  /// is off or the URL is ignored.
  static LogSpyEventSourceCall? startEventStream({
    required Uri url,
    String source = 'sse',
    Iterable<MapEntry<String, String>> headers = const [],
  }) {
    final runtime = LogSpyRuntime.instance;
    if (runtime == null) return null;
    return LogSpyEventSourceCall.start(runtime, url: url, source: source, headers: headers);
  }

  /// Returns a matching [LogSpyMockRule] when `LogSpyConfig.allowNetworkMock`
  /// is enabled; returns null otherwise.
  static LogSpyMockRule? matchMock(String method, Uri url) {
    final runtime = LogSpyRuntime.instance;
    if (runtime == null || !runtime.config.allowNetworkMock) return null;
    return runtime.mocks.match(method, url);
  }

  /// Registers a read-only [storage.LogSpyStorageProvider] so its entries
  /// appear in the on-device Storage tab and the web panel. Safe to call
  /// before `LogSpy.run` or when LOGSPY is off.
  static void registerStorageProvider(storage.LogSpyStorageProvider provider) =>
      storage.registerStorageProvider(provider);

  /// Unregisters a previously registered [storage.LogSpyStorageProvider] by
  /// [id].
  static void unregisterStorageProvider(String id) => storage.unregisterStorageProvider(id);

  /// Sends a log line from an add-on. [printedCopy] is the text the source
  /// also printed to the console; LOGSPY drops that printed copy so the line
  /// shows once. [source] names the add-on; `'talker'` lines are listed as
  /// Talker's, any other name (or none) as an integration's with its
  /// `sourceName` preserved.
  static void log({
    required LogSpyLevel level,
    required List<Object?> parts,
    String? tag,
    StackTrace? stackTrace,
    String? printedCopy,
    String? source,
  }) {
    final runtime = LogSpyRuntime.instance;
    if (runtime == null) return;
    if (printedCopy != null) runtime.console.suppress(printedCopy);
    final trimmed = source?.trim();
    runtime.emitLog(
      level: level,
      parts: parts,
      source: trimmed == 'talker' ? LogSpySource.talker : LogSpySource.integration,
      sourceName: (trimmed == null || trimmed.isEmpty) ? null : trimmed,
      tag: tag,
      stackTrace: stackTrace?.toString(),
    );
  }
}
