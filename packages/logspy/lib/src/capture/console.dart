import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/config.dart';
import '../core/runtime.dart';
import '../format/scrubber.dart';
import '../format/text.dart';
import '../model/entries.dart';
import 'errors.dart';

/// Captures `print` (through a zone) and `debugPrint` (by wrapping the
/// global callback), without changing what the app prints.
class ConsoleCapture {
  /// Creates console capture for [runtime].
  ConsoleCapture(this.runtime);

  /// The owning runtime.
  final LogSpyRuntime runtime;

  // In the zone of a `debugPrint` call that is not to be recorded.
  static final Object _unrecorded = Object();

  /// Most lines and characters one boxed entry collects before it is sent.
  static const int _maxBoxLines = 2000;
  static const int _maxBoxChars = 200 * 1024;

  // Lines debugPrint is about to hand to print, as print will see them
  // (split, and wrapped when a width is given); dropped from print capture,
  // once each, so each message shows once.
  final RecentLines _fromDebugPrint = RecentLines();

  // Text an add-on (Talker) already sent; matching printed copies are
  // dropped.
  final RecentLines _fromAddOns = RecentLines(ttl: const Duration(seconds: 2));

  // Printed lines, and what was recorded after them, in the order it came.
  final List<void Function()> _pending = [];
  Timer? _pendingTimer;
  bool _draining = false;
  final List<String> _box = [];
  int _boxChars = 0;
  ({DateTime time, String page})? _boxStart;
  Timer? _boxTimer;
  Timer? _boxDeadline;

  // The error that the app's own handler is dealing with now.
  FlutterErrorDetails? _handling;

  DebugPrintCallback? _previousDebugPrint;
  DebugPrintCallback? _ourDebugPrint;

  /// The zone specification that captures `print`.
  ZoneSpecification get zoneSpecification => ZoneSpecification(
        print: (self, parent, zone, line) {
          try {
            if (zone[_unrecorded] == true) {
              // Its copy is used up, so that the app's own print of the same
              // text still counts.
              _fromDebugPrint.take(line);
            } else if (runtime.capture.print) {
              onPrint(line);
            }
          } catch (_) {}
          parent.print(zone, line);
        },
      );

  /// Wraps the global `debugPrint`. It stays in place while
  /// `capture.debugPrint` is off, so that the `print` of such a text is not
  /// recorded either.
  void installDebugPrint() {
    // Each wrapper keeps its own previous callback: after a rehook, an older
    // wrapper may still be called from inside the newer one's chain.
    final previous = debugPrint;
    late final DebugPrintCallback ours;
    ours = (String? message, {int? wrapWidth}) {
      var record = true;
      try {
        // A superseded wrapper only passes through.
        if (identical(ours, _ourDebugPrint) && !LogSpyScrubber.busy) {
          record = runtime.capture.debugPrint;
          if (!record) {
            // debugPrintThrottled may print it later, from a timer of a call
            // that was recorded. `print` writes null as a word.
            _expectPrinted('$message', wrapWidth);
          } else if (message != null) {
            _expectPrinted(message, wrapWidth);
            final handling = _handling;
            final isCopy = handling != null && isErrorDump(message, handling);
            if (runtime.accepting && !isCopy) _queue(message, LogSpySource.debugPrint);
          }
        }
      } catch (_) {}
      if (record) {
        previous(message, wrapWidth: wrapWidth);
      } else {
        // The mark covers a debugPrint of the app that changes the text.
        runZoned(
          () => previous(message, wrapWidth: wrapWidth),
          zoneValues: {_unrecorded: true},
        );
      }
    };
    _previousDebugPrint = previous;
    _ourDebugPrint = ours;
    debugPrint = ours;
  }

  // debugPrint may hand print the whole message or one line at a time, and
  // cuts lines at wrapWidth; remember the lines as print will see them.
  void _expectPrinted(String message, int? wrapWidth) {
    for (final line in message.split('\n')) {
      _fromDebugPrint.add(line);
      if (wrapWidth == null) continue;
      final pieces = debugWordWrap(line, wrapWidth).toList();
      if (pieces.length == 1 && pieces.single == line) continue;
      pieces.forEach(_fromDebugPrint.add);
    }
  }

  /// Whether LOGSPY's wrapper is in the `debugPrint` chain.
  bool get debugPrintInstalled => _ourDebugPrint != null;

  /// Puts the earlier `debugPrint` back if nobody replaced ours since.
  void uninstallDebugPrint() {
    if (_ourDebugPrint != null && identical(debugPrint, _ourDebugPrint)) {
      debugPrint = _previousDebugPrint!;
    }
    _ourDebugPrint = null;
  }

  /// Runs [handler], the app's own handler of an error that LOGSPY has
  /// recorded. The text Flutter prints for the error is not recorded again.
  /// Whatever else the handler prints is.
  void whileHandling(FlutterErrorDetails details, void Function() handler) {
    final outer = _handling;
    _handling = details;
    try {
      handler();
    } finally {
      _handling = outer;
    }
  }

  /// Whether `debugPrint` is still LOGSPY's wrapper.
  bool get debugPrintHooked => _ourDebugPrint != null && identical(debugPrint, _ourDebugPrint);

  /// Re-wraps `debugPrint` if another package replaced it.
  void rehookDebugPrint() {
    if (_ourDebugPrint != null && !debugPrintHooked) installDebugPrint();
  }

  /// Marks [text] as already sent by an add-on, so its printed copy is
  /// dropped.
  void suppress(String text) {
    final clean = cleanPrinted(text).trim();
    if (clean.isEmpty) return;
    final firstLine = clean.split('\n').first.trim();
    _fromAddOns.add(firstLine.length > 120 ? firstLine.substring(0, 120) : firstLine);
  }

  /// Handles one `print` line.
  @visibleForTesting
  void onPrint(String line) {
    if (LogSpyScrubber.busy || _fromDebugPrint.take(line)) return;
    // Decided now, not when the queue drains: resume() may come first.
    if (!runtime.accepting) return;
    // Group boxed output (Talker, logger) into one entry.
    final plain = stripAnsi(line);
    if (_box.isNotEmpty || plain.contains('┌')) {
      _boxStart ??= _now;
      _box.add(line);
      _boxChars += line.length;
      _boxTimer?.cancel();
      // A box that never closes still ends: by size, or by age.
      _boxDeadline ??= Timer(const Duration(seconds: 1), _flushBox);
      if (plain.contains('└') ||
          plain.contains('┘') ||
          _box.length >= _maxBoxLines ||
          _boxChars >= _maxBoxChars) {
        _flushBox();
      } else {
        _boxTimer = Timer(const Duration(milliseconds: 120), _flushBox);
      }
      return;
    }
    _queue(line, LogSpySource.print);
  }

  /// Sends what is waiting now, so it counts as captured before a change.
  void flush() {
    _flushBox();
    _pendingTimer?.cancel();
    _drain();
  }

  /// Forgets what is waiting.
  void discard() {
    _boxTimer?.cancel();
    _boxDeadline?.cancel();
    _pendingTimer?.cancel();
    _boxTimer = _boxDeadline = _pendingTimer = null;
    _box.clear();
    _boxChars = 0;
    _boxStart = null;
    _pending.clear();
  }

  void _flushBox() {
    _boxTimer?.cancel();
    _boxTimer = null;
    _boxDeadline?.cancel();
    _boxDeadline = null;
    _boxChars = 0;
    final start = _boxStart;
    _boxStart = null;
    if (_box.isEmpty) return;
    final text = _box.join('\n');
    _box.clear();
    _queue(text, LogSpySource.print, start);
  }

  ({DateTime time, String page}) get _now => (time: DateTime.now(), page: runtime.currentRoute);

  // Printed text waits one event-loop turn so an add-on's stream event for
  // the same log (delivered as a microtask) can mark it as a duplicate.
  void _queue(String text, LogSpySource source, [({DateTime time, String page})? from]) {
    final (:time, :page) = from ?? _now;
    _pending.add(() {
      if (_fromAddOns.containedIn(cleanPrinted(text))) return;
      // Paused lines were never queued, so what is here goes out.
      runtime.emitLog(
        level: levelOf(text),
        parts: [text],
        source: source,
        time: time,
        page: page,
        ignorePause: true,
      );
    });
    _pendingTimer ??= Timer(Duration.zero, _drain);
  }

  /// Runs [publish] now, or after the printed lines that are waiting, so that
  /// everything is listed in the order the app wrote it.
  void inOrder(void Function() publish) {
    _pending.isEmpty || _draining ? publish() : _pending.add(publish);
  }

  void _drain() {
    _pendingTimer = null;
    final items = List.of(_pending);
    _pending.clear();
    _draining = true;
    for (final publish in items) {
      runtime.safely(publish);
    }
    _draining = false;
  }

  /// Guesses a level from common markers such as `[error]` or `WARNING`.
  static LogSpyLevel levelOf(String text) {
    final head = stripAnsi(text).toLowerCase();
    final probe = head.length > 200 ? head.substring(0, 200) : head;
    if (RegExp(r'\b(error|exception|fatal|critical|severe)\b').hasMatch(probe) ||
        probe.contains('[e]') ||
        probe.contains('⛔')) {
      return LogSpyLevel.error;
    }
    if (RegExp(r'\b(warn|warning)\b').hasMatch(probe) || probe.contains('[w]')) {
      return LogSpyLevel.warn;
    }
    if (RegExp(r'\b(info)\b').hasMatch(probe) || probe.contains('[i]')) {
      return LogSpyLevel.info;
    }
    if (RegExp(r'\b(debug|verbose|trace|fine)\b').hasMatch(probe)) {
      return LogSpyLevel.debug;
    }
    return LogSpyLevel.log;
  }
}
