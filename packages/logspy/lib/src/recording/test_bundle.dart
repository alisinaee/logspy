import '../core/runtime.dart';
import '../ui/export.dart';

/// Helper for `flutter test` / `integration_test` / Patrol suites to capture
/// a concise failure report when an E2E test fails in CI.
abstract final class LogSpyTestBundle {
  /// Captures a Markdown failure bundle for [testName] containing recent
  /// errors, failed requests, navigation steps, and console output.
  ///
  /// When [upload] is true and LOGSPY is connected to a server, also uploads
  /// the current recording buffer and appends the replay info.
  static Future<String> captureFailure({
    required String testName,
    Object? error,
    StackTrace? stackTrace,
    bool upload = false,
  }) async {
    final runtime = LogSpyRuntime.instance;
    if (runtime == null) {
      return '# CI Test Failure: $testName\n\nLOGSPY is disabled.';
    }
    final base = markdownBugReport(runtime);
    final out = StringBuffer()
      ..writeln('# CI Test Failure: $testName')
      ..writeln();
    if (error != null) {
      out
        ..writeln('**Error:** `$error`')
        ..writeln();
    }
    if (stackTrace != null) {
      out
        ..writeln('```')
        ..writeln(stackTrace.toString().trimRight())
        ..writeln('```')
        ..writeln();
    }
    out.writeln(base);
    if (upload && runtime.endpoints.hasServer && runtime.recorder.hasUploadable) {
      try {
        final count = await runtime.recorder.save(
          title: 'CI failure: $testName',
          note: error == null ? 'Test failed in CI.' : 'Failed with: $error',
        );
        out
          ..writeln()
          ..writeln(
              'Uploaded recording with $count items to `${runtime.endpoints.httpBase}/#/recordings`.');
      } catch (uploadError) {
        out
          ..writeln()
          ..writeln('Could not upload recording: `$uploadError`');
      }
    }
    return out.toString().trimRight();
  }
}
