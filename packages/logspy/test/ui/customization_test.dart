// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:logspy/src/ui/tokens.g.dart';

import 'ui_harness.dart';

LogSpyLogEntry _error(String id) => LogSpyLogEntry(
      id: id,
      time: DateTime(2026),
      level: LogSpyLevel.error,
      text: 'boom $id',
      source: LogSpySource.api,
    );

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await settle(tester);
  await tester.tap(finder);
  await settle(tester);
}

Future<void> _openSheet(WidgetTester tester) => _tap(tester, button);

const _flags = LogSpyTab.custom(id: 'flags', label: 'Flags', icon: Icons.flag, builder: _flagPage);
Widget _flagPage(BuildContext context) => const Center(child: Text('my flags'));

Widget _boom(BuildContext context) => throw StateError('tab broke');
Widget _boomButton(BuildContext context, LogSpyButtonState state) =>
    throw StateError('button broke');

void main() {
  group('defaults', () {
    testWidgets('look and sit where they did', (tester) async {
      screen(tester);
      final runtime = uiRuntime();
      await tester.pumpWidget(overlayApp(runtime));
      await settle(tester);
      expect(find.text('LS'), findsOneWidget);
      expect(tester.getSize(button), const Size(52, 52));
      expect(tester.getTopLeft(button).dx, 400 - 8 - 52);
      expect(tester.getTopLeft(button).dy, closeTo(8 + 0.7 * (800 - 16 - 52), 0.5));
      expect(find.byType(Opacity), findsNothing);
      final theme = themeOf(tester, button);
      expect(theme.background, LogSpyTokens.background);
      expect(theme.accent, LogSpyTokens.accent);
      expect(theme.brightness, Brightness.dark);
      expect(theme.radius, isNull);
      await openViewer(tester, runtime);
      expect(find.text('LOGSPY'), findsOneWidget);
      var last = -1.0;
      for (final tab in ['Console', 'Network', 'Routes', 'Errors', 'Storage', 'System']) {
        final x = tester.getTopLeft(find.text(tab)).dx;
        expect(x, greaterThan(last), reason: tab);
        last = x;
      }
      await finish(tester);
    });

    test('an empty LogSpyUi is the default', () {
      const ui = LogSpyUi();
      expect(ui.followAppTheme, isFalse);
      expect(ui.showButton, isTrue);
      expect(ui.button.label, 'LS');
      expect(ui.button.size, 52);
      expect(ui.button.idleOpacity, 1);
      expect(ui.openShortcut, isNull);
      expect(ui.openWithTwoFingerHold, isFalse);
      expect(ui.tabs, isNull);
    });
  });

  group('theme', () {
    testWidgets('ui.theme wins over config.theme', (tester) async {
      screen(tester);
      final runtime = uiRuntime(
        LogSpyUi(theme: LogSpyTheme.light()),
        LogSpyTheme.dark(accent: const Color(0xFF00FF00)),
      );
      await tester.pumpWidget(overlayApp(runtime));
      await settle(tester);
      expect(themeOf(tester, button).brightness, Brightness.light);
      await finish(tester);
    });

    testWidgets('followAppTheme takes the app colours and follows them', (tester) async {
      screen(tester);
      final runtime = uiRuntime(
        LogSpyUi(followAppTheme: true, theme: LogSpyTheme.dark().copyWith(radius: 2)),
      );
      ThemeData app(Color seed, Brightness b) => ThemeData(colorSchemeSeed: seed, brightness: b);
      await tester.pumpWidget(overlayApp(runtime, theme: app(Colors.green, Brightness.light)));
      await tester.pumpAndSettle();
      final first = themeOf(tester, button);
      expect(first.brightness, Brightness.light);
      expect(first.radius, 2);
      await tester.pumpWidget(overlayApp(runtime, theme: app(Colors.orange, Brightness.dark)));
      await tester.pumpAndSettle();
      final second = themeOf(tester, button);
      expect(second.brightness, Brightness.dark);
      expect(second.accent, isNot(first.accent));
      await finish(tester);
    });

    testWidgets('radius and fonts reach the sheet', (tester) async {
      screen(tester);
      final runtime = uiRuntime(LogSpyUi(
        theme: LogSpyTheme.dark().copyWith(radius: 0, fontFamily: 'Body', monoFontFamily: 'Code'),
      ));
      await tester.pumpWidget(overlayApp(runtime));
      await settle(tester);
      await _openSheet(tester);
      final data = Theme.of(tester.element(find.text('View logs')));
      expect(data.textTheme.bodyMedium?.fontFamily, 'Body');
      expect(
        data.filledButtonTheme.style?.shape?.resolve({}),
        const RoundedRectangleBorder(),
      );
      final value = tester.widget<SelectableText>(find.widgetWithText(SelectableText, 'default'));
      expect(value.style?.fontFamily, 'Code');
      await finish(tester);
    });
  });

  testWidgets('title and logo head the sheet and the viewer', (tester) async {
    screen(tester);
    final runtime = uiRuntime(const LogSpyUi(title: 'Acme', logo: Icon(Icons.bolt)));
    await tester.pumpWidget(overlayApp(runtime));
    await settle(tester);
    await _openSheet(tester);
    expect(find.text('Acme'), findsOneWidget);
    expect(find.byIcon(Icons.bolt), findsOneWidget);
    await openViewer(tester, runtime);
    expect(find.text('Acme'), findsOneWidget);
    expect(find.byIcon(Icons.bolt), findsOneWidget);
    await finish(tester);
  });

  group('button', () {
    testWidgets('label, icon, size, alignment and opacity', (tester) async {
      screen(tester);
      final runtime = uiRuntime(const LogSpyUi(
        button: LogSpyButton(
          label: 'QA',
          size: 30,
          alignment: Alignment.topLeft,
          idleOpacity: 0.4,
        ),
      ));
      await tester.pumpWidget(overlayApp(runtime));
      await settle(tester);
      expect(find.text('QA'), findsOneWidget);
      expect(tester.getSize(button), const Size(44, 44), reason: 'touch target');
      expect(tester.getTopLeft(button), const Offset(8, 8));
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 0.4);
      final press = await tester.startGesture(tester.getCenter(button));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 1);
      await press.up();
      await settle(tester);
      LogSpy.setUi(const LogSpyUi(button: LogSpyButton(icon: Icon(Icons.pets))));
      await settle(tester);
      expect(find.byIcon(Icons.pets), findsOneWidget);
      expect(find.text('LS'), findsNothing);
      await finish(tester);
    });

    testWidgets('a custom builder still drags, snaps, remembers and speaks', (tester) async {
      screen(tester);
      late LogSpyButtonState seen;
      final ui = LogSpyUi(
        button: LogSpyButton(
          builder: (context, state) {
            seen = state;
            return SizedBox(width: 120, height: 20, child: Text('n=${state.errorCount}'));
          },
        ),
      );
      final runtime = uiRuntime(ui);
      await tester.pumpWidget(overlayApp(runtime));
      runtime.store.addLog(_error('1'));
      await settle(tester);
      expect(seen.errorCount, 1);
      expect(seen.isTracking, isTrue);
      expect(seen.isRecording, isFalse);
      expect(seen.recordingSince, isNull);
      expect(tester.getSize(button), const Size(120, 44));
      expect(tester.getTopRight(button).dx, 392);
      expect(find.bySemanticsLabel(RegExp('LOGSPY, .*, 1 errors')), findsOneWidget);
      await tester.drag(button, const Offset(-300, -100));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(button).dx, 8);
      runtime.startRecording();
      await settle(tester);
      expect(seen.isRecording, isTrue);
      expect(seen.recordingSince, isNotNull);
      runtime.recorder.stop();
      await settle(tester);
      // A new start finds the place again.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(overlayApp(runtime));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(button).dx, 8);
      await _openSheet(tester);
      expect(sheet, findsOneWidget);
      await finish(tester);
    });

    testWidgets('a builder that throws leaves the standard button', (tester) async {
      screen(tester);
      final runtime = uiRuntime(const LogSpyUi(button: LogSpyButton(builder: _boomButton)));
      await tester.pumpWidget(overlayApp(runtime));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('LS'), findsOneWidget);
      expect(
        runtime.diagnostics.items.map((d) => d.message),
        contains(contains('button broke')),
      );
      await _openSheet(tester);
      expect(sheet, findsOneWidget);
      await finish(tester);
    });

    testWidgets('a builder that fills its parent stays small', (tester) async {
      screen(tester);
      final runtime = uiRuntime(
        LogSpyUi(button: LogSpyButton(builder: (c, s) => const ColoredBox(color: Colors.red))),
      );
      await tester.pumpWidget(overlayApp(runtime));
      await settle(tester);
      expect(tester.getSize(button).width, lessThanOrEqualTo(280));
      expect(tester.getSize(button).height, lessThanOrEqualTo(120));
      await finish(tester);
    });

    testWidgets('showButton hides it', (tester) async {
      screen(tester);
      final runtime = uiRuntime(const LogSpyUi(showButton: false));
      await tester.pumpWidget(overlayApp(runtime));
      await settle(tester);
      expect(button, findsNothing);
      await finish(tester);
    });
  });

  group('tabs', () {
    testWidgets('show what is listed, in order, with custom ones', (tester) async {
      screen(tester);
      final runtime = uiRuntime(
        const LogSpyUi(tabs: [LogSpyTab.network, _flags, LogSpyTab.console]),
      );
      await tester.pumpWidget(overlayApp(runtime));
      await openViewer(tester, runtime);
      expect(find.text('Routes'), findsNothing);
      expect(tester.getTopLeft(find.text('Network')).dx,
          lessThan(tester.getTopLeft(find.text('Flags')).dx));
      expect(find.textContaining('No requests yet'), findsOneWidget, reason: 'first tab shows');
      await _tap(tester, find.text('Flags'));
      expect(find.text('my flags'), findsOneWidget);
      expect(find.byIcon(Icons.flag), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.byTooltip('Copy all'), findsNothing);
      // The tab that was open goes away.
      LogSpy.setUi(const LogSpyUi(tabs: [LogSpyTab.system]));
      await settle(tester);
      expect(find.text('my flags'), findsNothing);
      expect(find.text('LOGSPY messages'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('a tab that throws says so and the rest works', (tester) async {
      screen(tester);
      final runtime = uiRuntime(const LogSpyUi(tabs: [
        LogSpyTab.custom(id: 'console', label: 'Broken', icon: Icons.error, builder: _boom),
        LogSpyTab.console,
      ]));
      await tester.pumpWidget(overlayApp(runtime));
      await openViewer(tester, runtime);
      expect(find.text('This tab could not be shown. tab broke'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _tap(tester, find.text('Console'));
      expect(find.textContaining('No console lines yet'), findsOneWidget);
      expect(find.text('The app'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('an empty list shows the built-in tabs', (tester) async {
      screen(tester);
      final runtime = uiRuntime(const LogSpyUi(tabs: []));
      await tester.pumpWidget(overlayApp(runtime));
      await openViewer(tester, runtime);
      expect(find.text('Console'), findsOneWidget);
      await finish(tester);
    });
  });

  group('menu', () {
    testWidgets('own items run after the sheet closes; errors are contained', (tester) async {
      screen(tester);
      var taps = 0;
      final runtime = uiRuntime(LogSpyUi(menuItems: [
        LogSpyMenuItem(label: 'Mine', icon: Icons.star, onTap: () => taps++),
        LogSpyMenuItem(label: 'Sync', icon: Icons.star, onTap: () => throw StateError('one')),
        LogSpyMenuItem(
            label: 'Async', icon: Icons.star, onTap: () async => throw StateError('two')),
      ]));
      await tester.pumpWidget(overlayApp(runtime));
      await settle(tester);
      for (final label in ['Mine', 'Sync', 'Async']) {
        await _openSheet(tester);
        await _tap(tester, find.text(label));
        expect(sheet, findsNothing);
      }
      expect(taps, 1);
      expect(find.text('Async failed: two'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await finish(tester);
    });

    testWidgets('built-in parts can be hidden', (tester) async {
      screen(tester);
      final runtime = uiRuntime(
        const LogSpyUi(hiddenMenuItems: {...LogSpyBuiltInItem.values}),
      )..actions.add('Do', () => null);
      await tester.pumpWidget(overlayApp(runtime));
      await settle(tester);
      await _openSheet(tester);
      for (final text in [
        'Track this device',
        'Start recording',
        'Offline, retrying',
        'Project',
        'Copy debug link',
        'Keep logs on this device',
        'View logs',
        'Settings',
        'Upload logs (nothing yet)',
        'Actions',
        'Do',
      ]) {
        expect(find.text(text), findsNothing, reason: text);
      }
      await finish(tester);
    });
  });

  testWidgets('strings replace the texts, numbers and names included', (tester) async {
    screen(tester);
    final runtime = uiRuntime(const LogSpyUi(
      strings: LogSpyStrings(
        viewLogs: 'Logbook',
        tabConsole: 'Lines',
        buttonLabel: '{count} broken, {title} {status}',
        actionDone: '{name} ok',
        copiedTab: 'Took {name}',
      ),
    ))
      ..actions.add('Ping', () => null);
    await tester.pumpWidget(overlayApp(runtime));
    runtime.store.addLog(_error('1'));
    await settle(tester);
    expect(find.bySemanticsLabel(RegExp('1 broken, LOGSPY')), findsOneWidget);
    await _openSheet(tester);
    await _tap(tester, find.text('Ping'));
    expect(find.text('Ping ok'), findsOneWidget);
    await _tap(tester, find.text('Logbook'));
    expect(find.text('Lines'), findsOneWidget);
    await finish(tester);
  });

  group('setUi', () {
    testWidgets('updates an open sheet and the button', (tester) async {
      screen(tester);
      final runtime = uiRuntime();
      await tester.pumpWidget(overlayApp(runtime));
      await settle(tester);
      await _openSheet(tester);
      LogSpy.setUi(LogSpyUi(
        title: 'New name',
        theme: LogSpyTheme.light(),
        button: const LogSpyButton(label: 'NN'),
        strings: const LogSpyStrings(viewLogs: 'Logbook'),
      ));
      await settle(tester);
      expect(find.text('New name'), findsOneWidget);
      expect(find.text('Logbook'), findsOneWidget);
      expect(find.text('NN'), findsOneWidget);
      expect(themeOf(tester, find.text('Logbook')).brightness, Brightness.light);
      await finish(tester);
    });

    testWidgets('updates an open viewer and keeps its tab and search', (tester) async {
      screen(tester);
      final runtime = uiRuntime();
      fill(runtime);
      await tester.pumpWidget(overlayApp(runtime));
      await openViewer(tester, runtime);
      await _tap(tester, find.text('Routes'));
      await tester.enterText(find.byType(TextField), 'long');
      await settle(tester);
      LogSpy.setUi(LogSpyUi(
        theme: LogSpyTheme.light(),
        strings: const LogSpyStrings(tabRoutes: 'Trail', textDirection: TextDirection.rtl),
      ));
      await settle(tester);
      expect(find.text('Trail'), findsOneWidget);
      expect(find.text('long'), findsOneWidget);
      expect(find.text('/a/rather/long/route/name/for/a/phone'), findsOneWidget);
      expect(Directionality.of(tester.element(find.text('Trail'))), TextDirection.rtl);
      expect(Directionality.of(tester.element(find.text('The app'))), TextDirection.ltr);
      await finish(tester);
    });

    testWidgets('during a build is safe', (tester) async {
      screen(tester);
      final runtime = uiRuntime();
      await tester.pumpWidget(overlayApp(
        runtime,
        home: Builder(builder: (context) {
          LogSpy.setUi(const LogSpyUi(button: LogSpyButton(label: 'B')));
          return const SizedBox.shrink();
        }),
      ));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('B'), findsOneWidget);
      await finish(tester);
    });

    test('does nothing while LOGSPY is off', () {
      expect(LogSpyRuntime.instance, isNull);
      LogSpy.setUi(const LogSpyUi(title: 'x'));
    });
  });

  group('open shortcut', () {
    const shortcut = SingleActivator(LogicalKeyboardKey.keyL, control: true);

    Future<List<LogicalKeyboardKey>> start(WidgetTester tester, LogSpyRuntime runtime) async {
      screen(tester);
      final keys = <LogicalKeyboardKey>[];
      await tester.pumpWidget(overlayApp(
        runtime,
        home: Focus(
          autofocus: true,
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent) keys.add(event.logicalKey);
            return KeyEventResult.ignored;
          },
          child: const SizedBox.expand(),
        ),
      ));
      await settle(tester);
      return keys;
    }

    Future<bool> chord(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      final handled = await tester.sendKeyDownEvent(key);
      await tester.sendKeyUpEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await settle(tester);
      return handled;
    }

    testWidgets('unset: keys are the app\'s', (tester) async {
      final keys = await start(tester, uiRuntime());
      expect(await chord(tester, LogicalKeyboardKey.keyL), isFalse);
      expect(keys, contains(LogicalKeyboardKey.keyL));
      expect(viewer, findsNothing);
      await finish(tester);
    });

    testWidgets('set: opens on a match only, and leaves others alone', (tester) async {
      final keys = await start(tester, uiRuntime(const LogSpyUi(openShortcut: shortcut)));
      expect(await chord(tester, LogicalKeyboardKey.keyK), isFalse);
      expect(keys, contains(LogicalKeyboardKey.keyK));
      expect(viewer, findsNothing);
      expect(await chord(tester, LogicalKeyboardKey.keyL), isTrue);
      expect(viewer, findsOneWidget);
      await finish(tester);
    });

    testWidgets('setUi adds and removes it', (tester) async {
      await start(tester, uiRuntime());
      LogSpy.setUi(const LogSpyUi(openShortcut: shortcut));
      await settle(tester);
      expect(await chord(tester, LogicalKeyboardKey.keyL), isTrue);
      LogSpy.setUi(const LogSpyUi());
      await settle(tester);
      expect(await chord(tester, LogicalKeyboardKey.keyL), isFalse);
      await finish(tester);
    });
  });

  group('two finger hold', () {
    late int taps;

    Future<void> start(WidgetTester tester, LogSpyRuntime runtime) async {
      screen(tester);
      taps = 0;
      await tester.pumpWidget(overlayApp(
        runtime,
        home: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => taps++,
          child: const SizedBox.expand(),
        ),
      ));
      await settle(tester);
    }

    Future<(TestGesture, TestGesture)> down(WidgetTester tester) async {
      final a = await tester.startGesture(const Offset(100, 300), pointer: 11);
      final b = await tester.startGesture(const Offset(250, 300), pointer: 12);
      return (a, b);
    }

    testWidgets('unset: nothing happens', (tester) async {
      await start(tester, uiRuntime());
      final (a, b) = await down(tester);
      await tester.pump(const Duration(seconds: 1));
      await a.up();
      await b.up();
      await settle(tester);
      expect(viewer, findsNothing);
      expect(taps, 1);
      await finish(tester);
    });

    testWidgets('set: a still hold opens the viewer and is not a tap', (tester) async {
      await start(tester, uiRuntime(const LogSpyUi(openWithTwoFingerHold: true)));
      final (a, b) = await down(tester);
      await tester.pump(const Duration(seconds: 1));
      await a.up();
      await b.up();
      await settle(tester);
      expect(viewer, findsOneWidget);
      expect(taps, 0);
      await finish(tester);
    });

    testWidgets('set: taps, moves, short holds and one finger are the app\'s', (tester) async {
      await start(tester, uiRuntime(const LogSpyUi(openWithTwoFingerHold: true)));
      await tester.tap(find.byType(GestureDetector).first);
      expect(taps, 1);
      var (a, b) = await down(tester);
      await tester.pump(const Duration(milliseconds: 200));
      await a.up();
      await b.up();
      expect(taps, 2);
      (a, b) = await down(tester);
      await b.moveBy(const Offset(0, 80));
      await tester.pump(const Duration(seconds: 1));
      await a.up();
      await b.up();
      final one = await tester.startGesture(const Offset(100, 300), pointer: 13);
      await tester.pump(const Duration(seconds: 1));
      await one.up();
      await settle(tester);
      expect(viewer, findsNothing);
      await finish(tester);
    });
  });

  group('LogSpyViewer', () {
    Widget page(Widget child) => Scaffold(appBar: AppBar(title: const Text('Debug')), body: child);
    final embedded = find.byKey(const ValueKey('logspy-embedded-viewer'));

    testWidgets('says LOGSPY is off', (tester) async {
      await tester.pumpWidget(MaterialApp(home: page(const LogSpyViewer())));
      expect(find.text('LOGSPY is off.'), findsOneWidget);
      expect(embedded, findsNothing);
    });

    testWidgets('works without the overlay', (tester) async {
      screen(tester, const Size(1200, 800));
      final runtime = uiRuntime();
      fill(runtime);
      await tester.pumpWidget(MaterialApp(home: page(const LogSpyViewer())));
      await settle(tester);
      expect(tester.getSize(embedded).width, 1200, reason: 'fills its parent, no centred panel');
      expect(find.byTooltip('Close'), findsNothing);
      await _tap(tester, find.text('Network'));
      await _tap(tester, find.textContaining('/v1/products'));
      expect(find.text('Copy cURL'), findsOneWidget);
      expect(find.byTooltip('Close'), findsNothing);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.text('Copy cURL'), findsNothing);
      expect(embedded, findsOneWidget);
      await _tap(tester, find.byTooltip('Clear all logs'));
      expect(find.text('All logs cleared'), findsOneWidget);
      LogSpy.setUi(const LogSpyUi(title: 'Changed'));
      await settle(tester);
      expect(find.text('Changed'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('works with the overlay, and with no app around it', (tester) async {
      screen(tester);
      final runtime = uiRuntime();
      await tester.pumpWidget(overlayApp(runtime, home: page(const LogSpyViewer())));
      await settle(tester);
      expect(embedded, findsOneWidget);
      expect(button, findsOneWidget);
      await openViewer(tester, runtime);
      expect(viewer, findsOneWidget);
      await finish(tester);

      // And with no app, in a parent without a height.
      uiRuntime();
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: SingleChildScrollView(child: LogSpyViewer()),
        ),
      );
      await settle(tester);
      expect(tester.getSize(embedded).height, 560);
      expect(tester.takeException(), isNull);
      await finish(tester);
    });
  });
}
