import 'dart:async';

import 'api.dart';
import 'events.dart';
import 'format.dart';
import 'session.dart';

/// What to wait for. The first thing that matches any set field wins.
class WaitCondition {
  /// Creates a condition. At least one field must be set.
  WaitCondition({this.log, this.request, this.error = false, this.route}) {
    if (log == null && request == null && route == null && !error) {
      throw LogspyException(
        'Say what to wait for: a log text, a request text, an error or a route.',
      );
    }
  }

  /// Text a console line must hold.
  final String? log;

  /// Text a finished request's method, URL or status must hold.
  final String? request;

  /// Any console error.
  final bool error;

  /// Text a navigation step's name or address must hold.
  final String? route;

  static bool _has(String haystack, String needle) =>
      haystack.toLowerCase().contains(needle.toLowerCase());

  /// The name of the field [event] satisfies, or null.
  String? match(LogspyEvent event) {
    final data = event.data;
    if (event.kind == LogspyEventKind.network) {
      if (request != null &&
          isFinished(data) &&
          _has(
            '${methodLabel(data)} ${data['url']} ${statusLabel(data)}',
            request!,
          )) {
        return 'request';
      }
    } else if (event.kind == LogspyEventKind.console) {
      final text = consoleText(data);
      final step = RouteStep.parse(text);
      if (step != null) {
        return route != null && _has('${step.name} ${step.address}', route!)
            ? 'route'
            : null;
      }
      if (error && data['logType'] == 'error') return 'error';
      if (log != null && _has(text, log!)) return 'log';
    }
    return null;
  }
}

/// A live event that satisfied a [WaitCondition].
typedef WaitMatch = ({String matched, LogspyEvent event});

/// Waits for something that happens after [since] (see [DeviceSession.mark]).
/// History never counts. Returns null when [cancel] completes first, and throws
/// [LogspyTimeoutException] after [timeout].
Future<WaitMatch?> waitForEvent(
  DeviceSession session,
  WaitCondition condition, {
  required Duration timeout,
  int since = 0,
  Future<void>? cancel,
}) async {
  final done = Completer<WaitMatch?>();
  void check(LogspyEvent event) {
    if (done.isCompleted || !event.live || event.sequence <= since) return;
    final matched = condition.match(event);
    if (matched != null) done.complete((matched: matched, event: event));
  }

  void lost() {
    if (!done.isCompleted) {
      done.completeError(LogspyException('Lost the connection to the server.'));
    }
  }

  // Subscribe and replay in one turn, so nothing slips between.
  final sub = session.events.listen(check);
  session.liveSince(since).forEach(check);
  unawaited(session.done.then((_) => lost()));
  unawaited(
    cancel?.then((_) {
      if (!done.isCompleted) done.complete(null);
    }),
  );
  final timer = Timer(timeout, () {
    if (!done.isCompleted) {
      done.completeError(
        LogspyTimeoutException(
          'Nothing matched within ${timeout.inSeconds} s.',
        ),
      );
    }
  });
  try {
    return await done.future;
  } finally {
    timer.cancel();
    unawaited(sub.cancel());
  }
}
