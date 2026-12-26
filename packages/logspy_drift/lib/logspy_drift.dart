/// Read-only Drift SQL query interceptor for LOGSPY.
///
/// ```dart
/// final db = MyDatabase(
///   NativeDatabase.memory().interceptWith(const LogSpyDriftInterceptor()),
/// );
/// ```
library;

import 'dart:async';

import 'package:drift/drift.dart';
import 'package:logspy/integration.dart';

/// Records Drift SQL statements, durations, and errors in LOGSPY without
/// changing query execution.
class LogSpyDriftInterceptor extends QueryInterceptor {
  /// Creates a [LogSpyDriftInterceptor].
  ///
  /// Queries slower than [slowQueryThreshold] are logged at `warn` level.
  LogSpyDriftInterceptor({
    this.slowQueryThreshold = const Duration(milliseconds: 250),
    this.includeArgs = false,
  });

  /// Threshold above which queries are flagged as warnings.
  final Duration slowQueryThreshold;

  /// Whether to include bound SQL arguments (off by default to reduce noise
  /// and avoid logging sensitive values unnecessarily; LOGSPY still scrubs them).
  final bool includeArgs;

  Future<T> _run<T>(String statement, List<Object?> args, Future<T> Function() action) async {
    if (!LogSpyIntegration.isActive) return action();
    final watch = Stopwatch()..start();
    try {
      final result = await action();
      watch.stop();
      final level = watch.elapsed >= slowQueryThreshold ? LogSpyLevel.warn : LogSpyLevel.debug;
      LogSpyIntegration.log(
        level: level,
        tag: 'drift',
        source: 'drift',
        parts: [
          '${watch.elapsedMilliseconds}ms $statement',
          if (includeArgs && args.isNotEmpty) {'args': args},
        ],
      );
      return result;
    } catch (error, stackTrace) {
      watch.stop();
      LogSpyIntegration.log(
        level: LogSpyLevel.error,
        tag: 'drift',
        source: 'drift',
        stackTrace: stackTrace,
        parts: [
          '${watch.elapsedMilliseconds}ms FAILED $statement',
          error,
        ],
      );
      rethrow;
    }
  }

  @override
  Future<int> runInsert(QueryExecutor executor, String statement, List<Object?> args) =>
      _run(statement, args, () => executor.runInsert(statement, args));

  @override
  Future<int> runUpdate(QueryExecutor executor, String statement, List<Object?> args) =>
      _run(statement, args, () => executor.runUpdate(statement, args));

  @override
  Future<int> runDelete(QueryExecutor executor, String statement, List<Object?> args) =>
      _run(statement, args, () => executor.runDelete(statement, args));

  @override
  Future<void> runCustom(QueryExecutor executor, String statement, List<Object?> args) =>
      _run(statement, args, () => executor.runCustom(statement, args));

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) =>
      _run(statement, args, () => executor.runSelect(statement, args));
}
