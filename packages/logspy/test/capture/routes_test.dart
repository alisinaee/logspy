// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logspy/src/capture/routes.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/entries.dart';

const LogSpyConfig _config = LogSpyConfig(enabled: true, server: 'srv:1');

/// Notifying the observer starts the runtime (`onBindingReady`). This keeps
/// the socket from reaching a real network: room creation fails at once.
LogSpyRuntime _runtime([LogSpyConfig config = _config]) {
  return http.runWithClient(
    () => LogSpyRuntime.forTest(config, activate: true),
    () => MockClient((_) async => http.Response('no', 503)),
  );
}

Route<void> _page(String? name) => MaterialPageRoute<void>(
      settings: RouteSettings(name: name),
      builder: (_) => const SizedBox(),
    );

void main() {
  tearDown(LogSpyRuntime.reset);

  group('route helpers', () {
    test('kindOf for a page route',
        () => expect(LogSpyNavigatorObserver.kindOf(_page('/a')), 'page'));

    test('kindOf for a PageRouteBuilder is a page', () {
      final route = PageRouteBuilder<void>(pageBuilder: (_, __, ___) => const SizedBox());
      expect(LogSpyNavigatorObserver.kindOf(route), 'page');
    });

    test('nameOf prefers the route name, then the type', () {
      expect(LogSpyNavigatorObserver.nameOf(_page('/settings')), '/settings');
      expect(LogSpyNavigatorObserver.nameOf(_page(null)), 'MaterialPageRoute');
      expect(LogSpyNavigatorObserver.nameOf(_page('')), 'MaterialPageRoute');
    });

    test('addressOf only for names that look like paths', () {
      expect(LogSpyNavigatorObserver.addressOf(_page('/a/b?x=1')), '/a/b?x=1');
      expect(LogSpyNavigatorObserver.addressOf(_page('home')), '');
      expect(LogSpyNavigatorObserver.addressOf(_page(null)), '');
    });
  });

  group('observer without navigation', () {
    test('does nothing when LOGSPY is off', () {
      expect(LogSpyRuntime.instance, isNull);
      expect(() => LogSpyNavigatorObserver().didPush(_page('/a'), null), returnsNormally);
    });

    test('does nothing when route capture is off', () {
      final runtime = _runtime(_config.copyWith(capture: const LogSpyCapture(routes: false)));
      LogSpyNavigatorObserver().didPush(_page('/a'), null);
      expect(runtime.store.routes, isEmpty);
    });

    test('push, pop, replace and remove give entries with the right operation', () {
      final runtime = _runtime();
      final observer = LogSpyNavigatorObserver();
      final home = _page('/home');
      final detail = _page('/detail');
      observer.didPush(home, null);
      observer.didPush(detail, home);
      observer.didPop(detail, home);
      observer.didReplace(newRoute: _page('/other'), oldRoute: home);
      observer.didRemove(home, null);
      expect(runtime.store.routes.map((e) => e.operation),
          ['push', 'push', 'pop', 'replace', 'remove']);
      expect(runtime.store.routes.map((e) => e.name),
          ['/home', '/detail', '/detail', '/other', '/home']);
      expect(runtime.store.routes.every((e) => e.kind == 'page'), isTrue);
      expect(runtime.store.routes.first.address, '/home');
      LogSpyRuntime.reset();
    });

    test('currentRoute follows pushes and falls back to the previous page on pop', () {
      final runtime = _runtime();
      final observer = LogSpyNavigatorObserver();
      final home = _page('/home');
      final detail = _page('/detail');
      observer.didPush(home, null);
      observer.didPush(detail, home);
      expect(runtime.currentRoute, '/detail');
      observer.didPop(detail, home);
      expect(runtime.currentRoute, '/home');
      LogSpyRuntime.reset();
    });

    test('a null route is ignored', () {
      final runtime = _runtime();
      LogSpyNavigatorObserver().didReplace(newRoute: null, oldRoute: _page('/x'));
      expect(runtime.store.routes, isEmpty);
      LogSpyRuntime.reset();
    });

    test('route entries are queued for the panel as console messages', () {
      final runtime = _runtime();
      LogSpyNavigatorObserver().didPush(_page('/home'), null);
      expect(runtime.socket.historyLength, 1);
      LogSpyRuntime.reset();
    });
  });

  group('in a real navigator', () {
    testWidgets('page, dialog and bottom sheet routes get the right kind and marker',
        (tester) async {
      final runtime = _runtime();
      final observer = LogSpyNavigatorObserver();
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(
        navigatorKey: navigatorKey,
        navigatorObservers: [observer],
        initialRoute: '/home',
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => Scaffold(body: Text('page ${settings.name}')),
        ),
      ));
      await tester.pump();
      final context = navigatorKey.currentContext!;

      unawaited_(navigatorKey.currentState!.pushNamed('/profile'));
      await tester.pumpAndSettle();

      unawaited_(
          showDialog<void>(context: context, builder: (_) => const AlertDialog(title: Text('hi'))));
      await tester.pumpAndSettle();
      navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();

      unawaited_(
          showModalBottomSheet<void>(context: context, builder: (_) => const SizedBox(height: 80)));
      await tester.pumpAndSettle();
      navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();

      navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();

      final entries = runtime.store.routes;
      String line(LogSpyRouteEntry e) => '${e.operation} ${e.kind} ${e.name}';
      expect(entries.map(line), [
        'push page /', // initialRoute '/home' first builds '/'
        'push page /home',
        'push page /profile',
        'push dialog DialogRoute',
        'pop dialog DialogRoute',
        'push sheet ModalBottomSheetRoute',
        'pop sheet ModalBottomSheetRoute',
        'pop page /profile',
      ]);

      // Page routes move the current route; dialogs and sheets do not.
      expect(runtime.currentRoute, '/home');

      // The marker the panel's routing tab reads.
      for (final e in entries) {
        final fields = e.toMarker().split('\x1f');
        expect(fields.length, 7);
        expect(fields[0], '[ROUTE]');
        expect(fields[1], e.operation);
        expect(fields[2], e.kind);
        expect(fields[3], e.name);
        expect(fields[4], e.address);
        expect(fields[5], '');
        expect(int.parse(fields[6]), e.time.millisecondsSinceEpoch);
      }
      expect(entries[2].toMarker(),
          startsWith('[ROUTE]\x1fpush\x1fpage\x1f/profile\x1f/profile\x1f\x1f'));
      expect(entries[3].toMarker(),
          startsWith('[ROUTE]\x1fpush\x1fdialog\x1fDialogRoute\x1f\x1f\x1f'));
      expect(entries[5].toMarker(),
          startsWith('[ROUTE]\x1fpush\x1fsheet\x1fModalBottomSheetRoute\x1f\x1f\x1f'));
      expect(runtime.socket.historyLength, entries.length);

      await _finish(tester);
    });

    testWidgets('replace is recorded', (tester) async {
      final runtime = _runtime();
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(
        navigatorKey: navigatorKey,
        navigatorObservers: [LogSpyNavigatorObserver()],
        initialRoute: '/a',
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const Scaffold(),
        ),
      ));
      unawaited_(navigatorKey.currentState!.pushReplacementNamed('/b'));
      await tester.pumpAndSettle();
      expect(runtime.store.routes.map((e) => '${e.operation} ${e.name}'),
          ['push /', 'push /a', 'replace /b']);
      expect(runtime.currentRoute, '/b');
      await _finish(tester);
    });
  });
}

/// Lets the runtime's start-up (device info timeout, failed room create) run
/// out, then stops it so no timer is left pending.
Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 4));
  LogSpyRuntime.reset();
  await tester.pump(const Duration(seconds: 1));
}

/// Fire and forget, for navigator futures that complete on pop.
void unawaited_(Future<Object?> future) {}
