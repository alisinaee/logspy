import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/capture/console.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/entries.dart';

const LogSpyConfig _config = LogSpyConfig(enabled: true, server: 'srv:1');

/// Lets the capture's zero-delay timers run.
Future<void> _settle([int ms = 0]) async {
  await Future<void>.delayed(Duration(milliseconds: ms));
  await Future<void>.delayed(Duration.zero);
}

void main() {
  late LogSpyRuntime runtime;
  late DebugPrintCallback originalDebugPrint;
  late List<String> parentLines;

  setUp(() {
    runtime = LogSpyRuntime.forTest(_config);
    originalDebugPrint = debugPrint;
    parentLines = [];
  });

  tearDown(() {
    runtime.console.uninstallDebugPrint();
    debugPrint = originalDebugPrint;
    LogSpyRuntime.reset();
  });

  /// Runs [body] in a zone with LOGSPY's spec, inside a zone that records
  /// what reaches the parent `print`.
  T inZone<T>(T Function() body) {
    return runZoned(
      () => runZoned(body, zoneSpecification: runtime.console.zoneSpecification),
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) => parentLines.add(line),
      ),
    );
  }

  void say(String text) =>
      runtime.emitLog(level: LogSpyLevel.info, parts: [text], source: LogSpySource.api);

  group('print', () {
    test('is recorded and still reaches the parent zone', () async {
      inZone(() {
        // ignore: avoid_print
        print('hello world');
      });
      await _settle();
      expect(parentLines, ['hello world']);
      expect(runtime.store.logs, hasLength(1));
      final e = runtime.store.logs.single;
      expect(e.text, 'hello world');
      expect(e.source, LogSpySource.print);
      expect(e.level, LogSpyLevel.log);
      expect(runtime.socket.historyLength, 1);
    });

    test('keeps the order of several lines', () async {
      inZone(() {
        for (final s in ['a', 'b', 'c']) {
          // ignore: avoid_print
          print(s);
        }
      });
      await _settle();
      expect(runtime.store.logs.map((e) => e.text), ['a', 'b', 'c']);
      expect(parentLines, ['a', 'b', 'c']);
    });

    test('keeps its place among everything else that is recorded', () async {
      runtime.console.installDebugPrint();
      inZone(() {
        // ignore: avoid_print
        print('1');
        say('2');
        debugPrint('3');
        say('4');
        say('5');
      });
      expect(runtime.store.logs, isEmpty);
      await _settle();
      expect(runtime.store.logs.map((e) => e.text), ['1', '2', '3', '4', '5']);
      // Nothing is waiting now.
      say('6');
      expect(runtime.store.logs.last.text, '6');
    });

    test('has the time and the page of the moment it was printed', () async {
      final sent = <Map<String, Object?>>[];
      runtime.recorder.onItem = (type, time, json) => sent.add({
            ...jsonDecode(json) as Map<String, Object?>,
            'at': time,
          });
      runtime.currentRoute = '/list';
      final before = DateTime.now();
      inZone(() {
        // ignore: avoid_print
        print('opening the item');
      });
      runtime.emitRoute(
        LogSpyRouteEntry(time: DateTime.now(), operation: 'push', kind: 'page', name: '/item'),
        page: '/item',
      );
      final after = DateTime.now();
      // Later than the clock's step.
      final until = after.add(const Duration(milliseconds: 5));
      while (DateTime.now().isBefore(until)) {}
      await _settle();
      expect(sent, hasLength(2));
      expect(sent.first['url'], '/list');
      expect(sent.last['url'], '/item');
      final time = runtime.store.logs.single.time;
      expect(time.isBefore(before) || time.isAfter(after), isFalse);
      expect(sent.first['time'], time.millisecondsSinceEpoch);
    });

    test('capture.print false still prints but records nothing', () async {
      runtime = LogSpyRuntime.forTest(
        _config.copyWith(capture: const LogSpyCapture(print: false)),
      );
      inZone(() {
        // ignore: avoid_print
        print('quiet');
      });
      await _settle();
      expect(parentLines, ['quiet']);
      expect(runtime.store.logs, isEmpty);
    });

    test('paused runtime records nothing but still prints', () async {
      runtime.paused = true;
      inZone(() {
        // ignore: avoid_print
        print('while paused');
      });
      await _settle();
      expect(parentLines, ['while paused']);
      expect(runtime.store.logs, isEmpty);
    });

    test('ANSI codes are stripped from the stored text only', () async {
      inZone(() {
        // ignore: avoid_print
        print('\x1b[31mred text\x1b[0m');
      });
      await _settle();
      expect(runtime.store.logs.single.text, 'red text');
      expect(parentLines.single, '\x1b[31mred text\x1b[0m');
    });

    test('an empty line is recorded as an empty entry', () async {
      inZone(() {
        // ignore: avoid_print
        print('');
      });
      await _settle();
      expect(runtime.store.logs.single.text, '');
    });
  });

  group('box drawn output', () {
    test('a complete box becomes one entry without the borders', () async {
      inZone(() {
        for (final line in ['┌──────────', '│ first', '│ second', '└──────────']) {
          // ignore: avoid_print
          print(line);
        }
      });
      await _settle();
      expect(runtime.store.logs, hasLength(1));
      expect(runtime.store.logs.single.text, 'first\nsecond');
      expect(parentLines, hasLength(4));
    });

    test('a box closed with ┘ also flushes at once', () async {
      inZone(() {
        for (final line in ['┌──┐', '│ x │', '└──┘']) {
          // ignore: avoid_print
          print(line);
        }
      });
      await _settle();
      expect(runtime.store.logs.single.text, 'x');
    });

    test('an unclosed box is flushed after 120 ms', () async {
      inZone(() {
        // ignore: avoid_print
        print('┌────');
        // ignore: avoid_print
        print('│ lonely');
      });
      await _settle();
      expect(runtime.store.logs, isEmpty);
      await _settle(200);
      expect(runtime.store.logs.single.text, 'lonely');
    });

    test('a plain line after a box is its own entry', () async {
      inZone(() {
        for (final line in ['┌──', '│ boxed', '└──', 'after']) {
          // ignore: avoid_print
          print(line);
        }
      });
      await _settle();
      expect(runtime.store.logs.map((e) => e.text), ['boxed', 'after']);
    });

    test('coloured box borders still group', () async {
      inZone(() {
        for (final line in [
          '\x1b[33m┌────\x1b[0m',
          '\x1b[33m│ warn me\x1b[0m',
          '\x1b[33m└────\x1b[0m'
        ]) {
          // ignore: avoid_print
          print(line);
        }
      });
      await _settle();
      expect(runtime.store.logs, hasLength(1));
      expect(runtime.store.logs.single.text, 'warn me');
    });
  });

  group('debugPrint', () {
    setUp(() {
      // The previous callback prints synchronously, as Flutter's own
      // debugPrintSynchronously does, so the test sees the print.
      debugPrint = debugPrintSynchronously;
      runtime.console.installDebugPrint();
    });

    test('is recorded once, not again through print', () async {
      inZone(() => debugPrint('framework says hi'));
      await _settle();
      expect(runtime.store.logs, hasLength(1));
      expect(runtime.store.logs.single.source, LogSpySource.debugPrint);
      expect(runtime.store.logs.single.text, 'framework says hi');
      expect(parentLines, ['framework says hi']);
    });

    test(
      'a multi-line message is one entry and its printed copy is dropped',
      () async {
        inZone(() => debugPrint('line one\nline two'));
        await _settle();
        expect(runtime.store.logs, hasLength(1));
        expect(runtime.store.logs.single.text, 'line one\nline two');
      },
    );

    test('a long text that Flutter prints bit by bit is recorded once', () {
      final text = List.generate(5000, (i) => 'node $i of the widget tree').join('\n');
      runtime.console.uninstallDebugPrint();
      debugPrint = debugPrintThrottled;
      runtime.console.installDebugPrint();
      fakeAsync((async) {
        inZone(() => debugPrint(text));
        async.elapse(const Duration(seconds: 1));
        expect(parentLines.length, lessThan(2000));
        async.elapse(const Duration(minutes: 1));
      });
      expect(parentLines, hasLength(5000));
      expect(runtime.store.logs.map((e) => e.text), [text]);
    });

    test(
      'a wrapped debugPrint is recorded once',
      () async {
        inZone(() => debugPrint('word ' * 30, wrapWidth: 40));
        await _settle();
        expect(runtime.store.logs, hasLength(1));
      },
    );

    test('a later identical print is recorded (only one copy was pending)', () async {
      inZone(() {
        debugPrint('same');
      });
      await _settle();
      inZone(() {
        // ignore: avoid_print
        print('same');
      });
      await _settle();
      expect(
          runtime.store.logs.map((e) => e.source), [LogSpySource.debugPrint, LogSpySource.print]);
    });

    test('a null message does not throw', () {
      expect(() => inZone(() => debugPrint(null)), returnsNormally);
    });

    test('uninstall puts the previous callback back', () {
      final ours = debugPrint;
      expect(runtime.console.debugPrintHooked, isTrue);
      runtime.console.uninstallDebugPrint();
      expect(identical(debugPrint, ours), isFalse);
      expect(runtime.console.debugPrintHooked, isFalse);
    });

    test('uninstall leaves a callback someone else installed', () {
      void other(String? message, {int? wrapWidth}) {}
      debugPrint = other;
      runtime.console.uninstallDebugPrint();
      expect(identical(debugPrint, other), isTrue);
    });

    test('rehook wraps again after another package replaced it', () {
      void other(String? message, {int? wrapWidth}) {}
      debugPrint = other;
      expect(runtime.console.debugPrintHooked, isFalse);
      runtime.console.rehookDebugPrint();
      expect(runtime.console.debugPrintHooked, isTrue);
    });
  });

  group('suppress', () {
    test('drops a printed copy of text an add-on already sent', () async {
      runtime.console.suppress('Talker says: user logged in');
      inZone(() {
        // ignore: avoid_print
        print('[INFO] Talker says: user logged in\nmore');
      });
      await _settle();
      expect(runtime.store.logs, isEmpty);
      expect(parentLines, hasLength(1));
    });

    test('uses the first line only and strips ANSI and borders', () async {
      runtime.console.suppress('\x1b[32m│ first line\x1b[0m\nsecond');
      inZone(() {
        // ignore: avoid_print
        print('xx first line xx');
      });
      await _settle();
      expect(runtime.store.logs, isEmpty);
    });

    test('does not drop unrelated prints', () async {
      runtime.console.suppress('something else');
      inZone(() {
        // ignore: avoid_print
        print('unrelated');
      });
      await _settle();
      expect(runtime.store.logs.single.text, 'unrelated');
    });

    test('blank text suppresses nothing', () async {
      runtime.console.suppress('   ');
      runtime.console.suppress('');
      inZone(() {
        // ignore: avoid_print
        print('visible');
      });
      await _settle();
      expect(runtime.store.logs, hasLength(1));
    });
  });

  group('levelOf', () {
    final cases = <String, LogSpyLevel>{
      'plain message': LogSpyLevel.log,
      'ERROR: boom': LogSpyLevel.error,
      'Unhandled Exception: x': LogSpyLevel.error,
      'fatal crash': LogSpyLevel.error,
      '[E] something': LogSpyLevel.error,
      '⛔ stop': LogSpyLevel.error,
      'WARNING: low disk': LogSpyLevel.warn,
      'warn: careful': LogSpyLevel.warn,
      '[W] hmm': LogSpyLevel.warn,
      '[INFO] started': LogSpyLevel.info,
      '[i] started': LogSpyLevel.info,
      'DEBUG cache hit': LogSpyLevel.debug,
      'verbose details': LogSpyLevel.debug,
      'fine-grained': LogSpyLevel.debug,
      '\x1b[31mERROR\x1b[0m coloured': LogSpyLevel.error,
      'errors are not words': LogSpyLevel.log,
      'information': LogSpyLevel.log,
    };
    cases.forEach((text, level) {
      test('"$text" is $level', () => expect(ConsoleCapture.levelOf(text), level));
    });

    test('error outranks warn and only the first 200 characters count', () {
      expect(ConsoleCapture.levelOf('warn then error'), LogSpyLevel.error);
      expect(ConsoleCapture.levelOf('${'x' * 250} error'), LogSpyLevel.log);
    });

    test('print lines get their level from the text', () async {
      inZone(() {
        // ignore: avoid_print
        print('ERROR: failed to load');
        // ignore: avoid_print
        print('WARN: slow');
      });
      await _settle();
      expect(runtime.store.logs.map((e) => e.level), [LogSpyLevel.error, LogSpyLevel.warn]);
    });
  });
}
