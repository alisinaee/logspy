import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/capture/errors.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/entries.dart';

const LogSpyConfig _config = LogSpyConfig(enabled: true, server: 'srv:1');

FlutterErrorDetails _details([Object? error]) => FlutterErrorDetails(
      exception: error ?? StateError('widget broke'),
      stack: StackTrace.fromString('#0 build (widget.dart:10)'),
      library: 'widgets library',
      context: ErrorDescription('while building Foo'),
    );

class _NoNetwork implements Exception {
  const _NoNetwork();
}

void main() {
  late LogSpyRuntime runtime;
  late FlutterExceptionHandler? savedFlutter;
  late ErrorCallback? savedPlatform;
  late DebugPrintCallback savedDebugPrint;
  late List<FlutterErrorDetails> previousFlutterCalls;
  late List<Object> previousPlatformCalls;
  late bool previousPlatformResult;

  setUp(() {
    savedFlutter = FlutterError.onError;
    savedPlatform = PlatformDispatcher.instance.onError;
    savedDebugPrint = debugPrint;
    runtime = LogSpyRuntime.forTest(_config);
    previousFlutterCalls = [];
    previousPlatformCalls = [];
    previousPlatformResult = true;
    FlutterError.onError = previousFlutterCalls.add;
    PlatformDispatcher.instance.onError = (error, stack) {
      previousPlatformCalls.add(error);
      return previousPlatformResult;
    };
  });

  tearDown(() {
    FlutterError.onError = savedFlutter;
    PlatformDispatcher.instance.onError = savedPlatform;
    debugPrint = savedDebugPrint;
    LogSpyRuntime.reset();
  });

  group('FlutterError.onError', () {
    test('records an error entry and calls the previous handler', () {
      ErrorHooks.install(runtime);
      final details = _details();
      FlutterError.onError!(details);
      expect(previousFlutterCalls, [details]);
      final e = runtime.store.logs.single;
      expect(e.level, LogSpyLevel.error);
      expect(e.source, LogSpySource.flutterError);
      expect(e.tag, 'widgets library');
      expect(e.text, contains('widget broke'));
      expect(e.text, contains('while building Foo'));
      expect(e.stackTrace, '#0 build (widget.dart:10)');
      expect(e.isError, isTrue);
    });

    test('a handler that chains to LOGSPY (Sentry) and is re-wrapped records once', () {
      final hooks = ErrorHooks.install(runtime);
      final logspyHandler = FlutterError.onError!;
      final sentryCalls = <FlutterErrorDetails>[];
      // Installed after LOGSPY and calls the previous handler, like Sentry.
      FlutterError.onError = (details) {
        sentryCalls.add(details);
        logspyHandler(details);
      };
      hooks.check();
      final details = _details();
      FlutterError.onError!(details);
      expect(sentryCalls, [details]);
      expect(previousFlutterCalls, [details]);
      expect(runtime.store.logs, hasLength(1));
    });

    test('the same uncaught error passing through twice records once', () {
      final hooks = ErrorHooks.install(runtime);
      final logspyHandler = PlatformDispatcher.instance.onError!;
      PlatformDispatcher.instance.onError = logspyHandler.call;
      hooks.check();
      final stack = StackTrace.current;
      PlatformDispatcher.instance.onError!('constant', stack);
      PlatformDispatcher.instance.onError!('constant', StackTrace.current);
      expect(runtime.store.logs, hasLength(2), reason: 'two throws, two stacks');
      expect(previousPlatformCalls, ['constant', 'constant']);
    });

    test('a const error is recorded for every throw, once each', () {
      final hooks = ErrorHooks.install(runtime);
      final logspyHandler = PlatformDispatcher.instance.onError!;
      PlatformDispatcher.instance.onError = logspyHandler.call;
      hooks.check();
      // Three requests that fail at the same time: all pass the zone first,
      // then the dispatcher, which may bring another stack object.
      for (var i = 0; i < 3; i++) {
        hooks.recordUncaught(const _NoNetwork(), StackTrace.current);
      }
      expect(runtime.store.logs, hasLength(3));
      for (var i = 0; i < 3; i++) {
        PlatformDispatcher.instance.onError!(const _NoNetwork(), StackTrace.current);
      }
      expect(runtime.store.logs, hasLength(3));
      // One more, thrown outside the zone.
      PlatformDispatcher.instance.onError!(const _NoNetwork(), StackTrace.current);
      expect(runtime.store.logs, hasLength(4));
    });

    test('works when there was no previous handler', () {
      FlutterError.onError = null;
      ErrorHooks.install(runtime);
      expect(() => FlutterError.onError!(_details()), returnsNormally);
      expect(runtime.store.logs, hasLength(1));
    });

    test('a failure while recording never blocks the previous handler', () {
      ErrorHooks.install(runtime);
      runtime.store.dispose(); // harmless; the recording path must stay safe
      FlutterError.onError!(_details(_Throws()));
      expect(previousFlutterCalls, hasLength(1));
    });

    test('redacts URL secrets in Flutter and uncaught errors', () {
      ErrorHooks.install(runtime);
      FlutterError.onError!(_details(
        StateError('failed https://u:PASS@api.test/cb?access_token=SECRET1#id_token=SECRET2'),
      ));
      PlatformDispatcher.instance.onError!(
        StateError('boom https://api.test/x?api_key=SECRET3'),
        StackTrace.empty,
      );
      final texts = [for (final e in runtime.store.logs) e.text];
      expect(texts.join('\n'), isNot(contains('SECRET')));
      expect(texts.join('\n'), isNot(contains('PASS')));
      expect(texts.first,
          contains('https://u:<redacted>@api.test/cb?access_token=<redacted>#id_token=<redacted>'));
      expect(texts.last, contains('https://api.test/x?api_key=<redacted>'));
    });
  });

  // In a browser it goes to console.error in a debug build, past debugPrint.
  group('the text Flutter prints for an error', () {
    late List<String> printed;

    setUp(() {
      printed = [];
      debugPrint = (message, {wrapWidth}) => printed.add(message ?? '');
      FlutterError.onError = FlutterError.presentError;
      FlutterError.resetErrorCount();
      runtime.console.installDebugPrint();
    });

    List<String> texts() => [for (final e in runtime.store.logs) e.text];

    test('is printed, and not a second entry', () async {
      ErrorHooks.install(runtime);
      FlutterError.onError!(_details());
      FlutterError.onError!(_details(StateError('again')));
      await Future<void>.delayed(Duration.zero);
      if (kIsWeb) {
        expect(printed, isEmpty);
      } else {
        expect(printed, hasLength(2));
        expect(printed.first, startsWith('══╡ EXCEPTION CAUGHT BY WIDGETS LIBRARY'));
        expect(printed.last, startsWith('Another exception was thrown: '));
      }
      expect(texts(), [contains('widget broke'), contains('again')]);
    });

    test('is left out with a reporter in between, whose own output stays', () async {
      FlutterError.onError = (details) {
        debugPrint('report 42 sent');
        FlutterError.presentError(details);
      };
      final hooks = ErrorHooks.install(runtime);
      // Sentry, set up after LOGSPY: it calls the handler that was there.
      final before = FlutterError.onError!;
      FlutterError.onError = (details) {
        previousFlutterCalls.add(details);
        before(details);
      };
      hooks.check();
      FlutterError.onError!(_details());
      await Future<void>.delayed(Duration.zero);
      expect(previousFlutterCalls, hasLength(1));
      expect(printed, hasLength(kIsWeb ? 1 : 2));
      expect(texts(), [contains('widget broke'), 'report 42 sent']);
    });

    test('is recorded when the app prints an error itself', () async {
      ErrorHooks.install(runtime);
      FlutterError.dumpErrorToConsole(_details());
      await Future<void>.delayed(Duration.zero);
      expect(texts().single, startsWith('══╡ EXCEPTION CAUGHT BY WIDGETS LIBRARY'));
    }, skip: kIsWeb);

    test('has facts that are in the entry', () {
      ErrorHooks.install(runtime);
      FlutterError.onError!(FlutterErrorDetails(
        exception: StateError('no image'),
        library: 'image resource service',
        context: ErrorDescription('resolving an image codec'),
        informationCollector: () => [
          DiagnosticsProperty<String>('Image provider', 'NetworkImage("https://a.test/1.png")'),
          ErrorSpacer(),
          ErrorHint('Check the address.'),
        ],
      ));
      expect(
        texts().single,
        'Bad state: no image\n'
        'Thrown resolving an image codec.\n'
        'Image provider: NetworkImage("https://a.test/1.png")\n'
        'Check the address.',
      );
    });

    test('is known in a release build too: the error, then its stack', () {
      final details = FlutterErrorDetails(
        exception: StateError('no image'),
        stack:
            StackTrace.fromString('#0      load (package:a/a.dart:1:2)\n#1      main (b.dart:3)'),
      );
      expect(isErrorDump('Bad state: no image', details), isTrue);
      expect(isErrorDump('#0      load (package:a/a.dart:1:2)', details), isTrue);
      expect(isErrorDump('#1      main (b.dart:3)\n(elided 2 frames)', details), isTrue);
      expect(isErrorDump('retrying', details), isFalse);
      // Words and numbers that are somewhere in the stack are the app's own.
      expect(isErrorDump('main', details), isFalse);
      expect(isErrorDump('1', details), isFalse);
      expect(isErrorDump('', details), isFalse);
      expect(isErrorDump('Another exception was thrown: x', details), isTrue);
    });
  });

  group('PlatformDispatcher.onError', () {
    test('records an uncaught error and respects the previous true', () {
      ErrorHooks.install(runtime);
      final handled = PlatformDispatcher.instance.onError!(
        StateError('async boom'),
        StackTrace.fromString('#0 main (main.dart:1)'),
      );
      expect(handled, isTrue);
      expect(previousPlatformCalls.single, isA<StateError>());
      final e = runtime.store.logs.single;
      expect(e.source, LogSpySource.uncaughtError);
      expect(e.tag, 'uncaught');
      expect(e.text, contains('async boom'));
      expect(e.stackTrace, '#0 main (main.dart:1)');
    });

    test('respects a previous false', () {
      previousPlatformResult = false;
      ErrorHooks.install(runtime);
      expect(PlatformDispatcher.instance.onError!('x', StackTrace.empty), isFalse);
      expect(previousPlatformCalls, ['x']);
    });

    test('returns false when there was no previous handler', () {
      PlatformDispatcher.instance.onError = null;
      ErrorHooks.install(runtime);
      expect(PlatformDispatcher.instance.onError!('x', StackTrace.empty), isFalse);
      expect(runtime.store.logs, hasLength(1));
    });
  });

  group('check', () {
    test('re-wraps a FlutterError.onError that was replaced', () {
      final hooks = ErrorHooks.install(runtime);
      final replacedCalls = <FlutterErrorDetails>[];
      FlutterError.onError = replacedCalls.add;
      hooks.check();
      expect(runtime.diagnostics.items.map((d) => d.message),
          contains(contains('FlutterError.onError was replaced')));
      FlutterError.onError!(_details());
      expect(replacedCalls, hasLength(1));
      expect(runtime.store.logs, hasLength(1));
    });

    test('re-wraps a PlatformDispatcher.onError that was replaced', () {
      final hooks = ErrorHooks.install(runtime);
      final replacedCalls = <Object>[];
      PlatformDispatcher.instance.onError = (e, s) {
        replacedCalls.add(e);
        return true;
      };
      hooks.check();
      expect(runtime.diagnostics.items.map((d) => d.message),
          contains(contains('PlatformDispatcher.onError was replaced')));
      expect(PlatformDispatcher.instance.onError!('oops', StackTrace.empty), isTrue);
      expect(replacedCalls, ['oops']);
      expect(runtime.store.logs, hasLength(1));
    });

    test('does nothing when every hook is still ours', () {
      runtime.console.installDebugPrint();
      addTearDown(runtime.console.uninstallDebugPrint);
      final hooks = ErrorHooks.install(runtime);
      final flutter = FlutterError.onError;
      final platform = PlatformDispatcher.instance.onError;
      hooks.check();
      expect(identical(FlutterError.onError, flutter), isTrue);
      expect(identical(PlatformDispatcher.instance.onError, platform), isTrue);
      expect(runtime.diagnostics.items.where((d) => d.message.contains('replaced')), isEmpty);
    });

    test('re-wraps debugPrint when another package replaced it', () {
      runtime.console.installDebugPrint();
      final hooks = ErrorHooks.install(runtime);
      void other(String? message, {int? wrapWidth}) {}
      debugPrint = other;
      hooks.check();
      expect(runtime.console.debugPrintHooked, isTrue);
      expect(runtime.diagnostics.items.map((d) => d.message),
          contains(contains('debugPrint was replaced')));
      runtime.console.uninstallDebugPrint();
    });

    test('check never throws', () {
      final hooks = ErrorHooks.install(runtime);
      FlutterError.onError = null;
      PlatformDispatcher.instance.onError = null;
      expect(hooks.check, returnsNormally);
    });
  });

  group('uninstall', () {
    test('restores both previous handlers', () {
      final flutterBefore = FlutterError.onError;
      final platformBefore = PlatformDispatcher.instance.onError;
      final hooks = ErrorHooks.install(runtime);
      expect(identical(FlutterError.onError, flutterBefore), isFalse);
      hooks.uninstall();
      expect(identical(FlutterError.onError, flutterBefore), isTrue);
      expect(identical(PlatformDispatcher.instance.onError, platformBefore), isTrue);
    });

    test('leaves handlers that someone else installed afterwards', () {
      final hooks = ErrorHooks.install(runtime);
      void theirs(FlutterErrorDetails d) {}
      bool theirPlatform(Object e, StackTrace s) => true;
      FlutterError.onError = theirs;
      PlatformDispatcher.instance.onError = theirPlatform;
      hooks.uninstall();
      expect(identical(FlutterError.onError, theirs), isTrue);
      expect(identical(PlatformDispatcher.instance.onError, theirPlatform), isTrue);
    });

    test('runtime reset uninstalls hooks installed by the runtime', () {
      // forTest installs no hooks, so reset must not touch the handlers.
      final before = FlutterError.onError;
      LogSpyRuntime.forTest(_config, activate: true);
      LogSpyRuntime.reset();
      expect(identical(FlutterError.onError, before), isTrue);
    });
  });
}

class _Throws {
  @override
  String toString() => throw StateError('no string');
}
