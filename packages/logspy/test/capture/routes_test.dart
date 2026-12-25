// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logspy/src/capture/routes.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/remote_settings.dart';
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

class _SheetResult {}

class _BottomItem {}

class _DialogResult {}

class _BottomTabRoute extends MaterialPageRoute<void> {
  _BottomTabRoute() : super(builder: (_) => const SizedBox());
}

void main() {
  tearDown(LogSpyRuntime.reset);

  group('route helpers', () {
    test('kindOf for a page route',
        () => expect(LogSpyNavigatorObserver.kindOf(_page('/a')), 'page'));

    test('kindOf for a PageRouteBuilder is a page', () {
      final route = PageRouteBuilder<void>(pageBuilder: (_, __, ___) => const SizedBox());
      expect(LogSpyNavigatorObserver.kindOf(route), 'page');
    });

    test('kindOf looks at the route and not at the type of its result', () {
      final kinds = <Route<Object?>, String>{
        MaterialPageRoute<_SheetResult>(builder: (_) => const SizedBox()): 'page',
        MaterialPageRoute<List<_BottomItem>>(builder: (_) => const SizedBox()): 'page',
        MaterialPageRoute<_DialogResult>(builder: (_) => const SizedBox()): 'page',
        _BottomTabRoute(): 'page',
        RawDialogRoute<_SheetResult>(pageBuilder: (_, __, ___) => const SizedBox()): 'dialog',
        ModalBottomSheetRoute<_DialogResult>(
          builder: (_) => const SizedBox(),
          isScrollControlled: false,
        ): 'sheet',
      };
      kinds.forEach((route, kind) {
        expect(LogSpyNavigatorObserver.kindOf(route), kind, reason: '${route.runtimeType}');
      });
    });

    test('nameOf is the name of the route', () {
      expect(LogSpyNavigatorObserver.nameOf(_page('/settings')), '/settings');
      expect(LogSpyNavigatorObserver.isNamed(_page('/settings')), isTrue);
    });

    test('nameOf without a name says what is known, and no class of the framework', () {
      Widget none(BuildContext _) => const SizedBox();
      final names = <Route<Object?>, String>{
        _page(null): 'Unnamed page',
        _page(''): 'Unnamed page',
        PageRouteBuilder<void>(pageBuilder: (_, __, ___) => const SizedBox()): 'Unnamed page',
        RawDialogRoute<void>(pageBuilder: (_, __, ___) => const SizedBox()): 'Unnamed dialog',
        ModalBottomSheetRoute<void>(builder: none, isScrollControlled: false): 'Unnamed sheet',
        CupertinoModalPopupRoute<void>(builder: none): 'Unnamed dialog',
        // The app's own classes say more.
        _BottomTabRoute(): '_BottomTabRoute',
      };
      names.forEach((route, name) {
        expect(LogSpyNavigatorObserver.nameOf(route), name, reason: '${route.runtimeType}');
      });
      expect(LogSpyNavigatorObserver.isNamed(_page(null)), isFalse);
      expect(LogSpyNavigatorObserver.isNamed(_BottomTabRoute()), isTrue);
    });

    test('nameOf fills in the parameters that a router passes along', () {
      Route<void> route(String name, Object? arguments) => MaterialPageRoute<void>(
            settings: RouteSettings(name: name, arguments: arguments),
            builder: (_) => const SizedBox(),
          );
      String nameOf(String name, Object? arguments) =>
          LogSpyNavigatorObserver.nameOf(route(name, arguments));
      expect(nameOf('product/:id', {'id': '240', 'from': 'home'}), 'product/240');
      expect(nameOf('/a/:b/c/:d_e', {'b': '1', 'd_e': '2'}), '/a/1/c/2');
      expect(nameOf('/a/:b', {'c': '1'}), '/a/:b');
      expect(nameOf('/a/:b', null), '/a/:b');
      expect(nameOf('/a/:b', 'x'), '/a/:b');
      expect(LogSpyNavigatorObserver.addressOf(route('/a/:b', {'b': '1'})), '/a/1');
    });

    test('addressOf only for names that look like paths', () {
      expect(LogSpyNavigatorObserver.addressOf(_page('/a/b?x=1')), '/a/b?x=1');
      expect(LogSpyNavigatorObserver.addressOf(_page('home')), '');
      expect(LogSpyNavigatorObserver.addressOf(_page(null)), '');
    });

    test('secret query and fragment params in route names and paths are redacted', () {
      final r = _page('/auth/callback?access_token=SECRET1&tab=1#id_token=SECRET2');
      expect(
        LogSpyNavigatorObserver.nameOf(r),
        '/auth/callback?access_token=<redacted>&tab=1#id_token=<redacted>',
      );
      expect(
        LogSpyNavigatorObserver.addressOf(r),
        '/auth/callback?access_token=<redacted>&tab=1#id_token=<redacted>',
      );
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
        'push dialog Unnamed dialog',
        'pop dialog Unnamed dialog',
        'push sheet Unnamed sheet',
        'pop sheet Unnamed sheet',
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
          startsWith('[ROUTE]\x1fpush\x1fdialog\x1fUnnamed dialog\x1f\x1f\x1f'));
      expect(entries[5].toMarker(),
          startsWith('[ROUTE]\x1fpush\x1fsheet\x1fUnnamed sheet\x1f\x1f\x1f'));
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

  group('the current page', () {
    late LogSpyRuntime runtime;
    late NavigatorState navigator;

    Future<void> start(WidgetTester tester) async {
      runtime = _runtime();
      final key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(
        navigatorKey: key,
        navigatorObservers: [LogSpyNavigatorObserver()],
        initialRoute: '/list',
        onGenerateInitialRoutes: (name) => [_page(name)],
        onGenerateRoute: (settings) => _page(settings.name),
      ));
      navigator = key.currentState!;
    }

    void dialog() => unawaited_(showDialog<void>(
          context: navigator.context,
          routeSettings: const RouteSettings(name: '/sure'),
          builder: (_) => const Dialog(),
        ));

    testWidgets('is the one below when a page opened from a dialog closes', (tester) async {
      await start(tester);
      dialog();
      await tester.pumpAndSettle();
      expect(runtime.currentRoute, '/list');
      unawaited_(navigator.pushNamed('/detail'));
      await tester.pumpAndSettle();
      expect(runtime.currentRoute, '/detail');
      navigator.pop();
      await tester.pumpAndSettle();
      expect(runtime.currentRoute, '/list');
      navigator.pop();
      await tester.pumpAndSettle();
      expect(runtime.currentRoute, '/list');
      await _finish(tester);
    });

    testWidgets('stays right when routes are removed and replaced', (tester) async {
      await start(tester);
      final [middle, top] = [_page('/middle'), _page('/top')];
      unawaited_(navigator.push<void>(middle));
      unawaited_(navigator.push<void>(top));
      await tester.pumpAndSettle();
      expect(runtime.currentRoute, '/top');

      final other = _page('/other');
      navigator.replace(oldRoute: middle, newRoute: other);
      await tester.pumpAndSettle();
      expect(runtime.currentRoute, '/top');

      navigator.removeRoute(top);
      await tester.pumpAndSettle();
      expect(runtime.currentRoute, '/other');

      unawaited_(navigator.pushNamed('/end'));
      navigator.removeRoute(other);
      await tester.pumpAndSettle();
      expect(runtime.currentRoute, '/end');

      unawaited_(navigator.pushNamedAndRemoveUntil('/login', (_) => false));
      await tester.pumpAndSettle();
      expect(runtime.currentRoute, '/login');
      await _finish(tester);
    });

    testWidgets('is known after a pause', (tester) async {
      await start(tester);
      runtime.paused = true;
      unawaited_(navigator.pushNamed('/card'));
      await tester.pumpAndSettle();
      runtime.paused = false;
      expect(runtime.currentRoute, '/card');
      expect(runtime.store.routes.map((e) => e.name), ['/list']);
      await _finish(tester);
    });

    testWidgets('is that of a navigator inside, also after a dialog or a page above both',
        (tester) async {
      await start(tester);
      final inner = GlobalKey<NavigatorState>();
      unawaited_(navigator.push<void>(MaterialPageRoute<void>(
        builder: (_) => Navigator(
          key: inner,
          observers: [LogSpyNavigatorObserver()],
          initialRoute: '/tab',
          onGenerateInitialRoutes: (_, name) => [_page(name)],
          onGenerateRoute: (settings) => _page(settings.name),
        ),
      )));
      await tester.pumpAndSettle();
      unawaited_(inner.currentState!.pushNamed('/tab/item'));
      await tester.pumpAndSettle();
      expect(runtime.currentRoute, '/tab/item');

      dialog();
      await tester.pumpAndSettle();
      navigator.pop();
      await tester.pumpAndSettle();
      expect(runtime.currentRoute, '/tab/item');

      unawaited_(navigator.pushNamed('/settings'));
      await tester.pumpAndSettle();
      expect(runtime.currentRoute, '/settings');
      navigator.pop();
      await tester.pumpAndSettle();
      expect(runtime.currentRoute, '/tab/item');

      navigator.pop();
      await tester.pumpAndSettle();
      expect(runtime.currentRoute, '/list');
      await _finish(tester);
    });

    group('with tabs, as go_router builds them', () {
      final branches = [GlobalKey<NavigatorState>(), GlobalKey<NavigatorState>()];

      // Since version 17, go_router passes the steps of the inner navigators on
      // to the observers of the router.
      Future<void> startTabs(
        WidgetTester tester, {
        required bool ownObservers,
        bool rootObserver = true,
        TransitionBuilder? builder,
      }) async {
        runtime = _runtime();
        final root = LogSpyNavigatorObserver();
        final own = [
          for (final _ in branches) [if (ownObservers) LogSpyNavigatorObserver()],
        ];
        final key = GlobalKey<NavigatorState>();
        await tester.pumpWidget(MaterialApp(
          navigatorKey: key,
          navigatorObservers: [if (rootObserver) root],
          builder: builder,
          home: _Tabs(
            builder: (index) => Navigator(
              key: branches[index],
              observers: [
                ...own[index],
                if (rootObserver) _Merged([root])
              ],
              onGenerateInitialRoutes: (_, __) => [_page('/tab$index')],
              onGenerateRoute: (settings) => _page(settings.name),
            ),
          ),
        ));
        navigator = key.currentState!;
        await tester.pumpAndSettle();
      }

      List<String> steps() => [
            for (final e in runtime.store.routes) '${e.operation} ${e.kind} ${e.name}',
          ];

      for (final ownObservers in [true, false]) {
        final how = ownObservers ? 'an observer for each navigator' : 'one observer for all';
        testWidgets('each step is recorded once, with $how', (tester) async {
          await startTabs(tester, ownObservers: ownObservers);
          unawaited_(branches[0].currentState!.pushNamed('/item'));
          await tester.pumpAndSettle();
          branches[0].currentState!.pop();
          await tester.pumpAndSettle();
          unawaited_(branches[0].currentState!.pushReplacementNamed('/other'));
          await tester.pumpAndSettle();
          expect(steps(), [
            'push page /',
            'push page /tab0',
            'push page /item',
            'pop page /item',
            'replace page /other',
          ]);
          expect(runtime.socket.historyLength, 5);
          await _finish(tester);
        });

        testWidgets('the page is that of the open tab, with $how', (tester) async {
          await startTabs(tester, ownObservers: ownObservers);
          expect(runtime.currentRoute, '/tab0');
          unawaited_(branches[0].currentState!.pushNamed('/item'));
          await tester.pumpAndSettle();
          expect(runtime.currentRoute, '/item');

          tester.state<_TabsState>(find.byType(_Tabs)).open(1);
          await tester.pumpAndSettle();
          expect(runtime.currentRoute, '/tab1');
          unawaited_(branches[1].currentState!.pushNamed('/found'));
          await tester.pumpAndSettle();
          expect(runtime.currentRoute, '/found');

          // Above the tabs, and back.
          unawaited_(navigator.push<void>(_page('/settings')));
          await tester.pumpAndSettle();
          expect(runtime.currentRoute, '/settings');
          navigator.pop();
          await tester.pumpAndSettle();
          expect(runtime.currentRoute, '/found');

          branches[1].currentState!.pop();
          await tester.pumpAndSettle();
          expect(runtime.currentRoute, '/tab1');

          // A tab that is still there. No page is opened or closed.
          tester.state<_TabsState>(find.byType(_Tabs)).open(0);
          await tester.pumpAndSettle();
          expect(runtime.currentRoute, '/item');
          branches[0].currentState!.pop();
          await tester.pumpAndSettle();
          expect(runtime.currentRoute, '/tab0');
          await _finish(tester);
        });

        Future<void> open(WidgetTester tester, int index) async {
          tester.state<_TabsState>(find.byType(_Tabs)).open(index);
          await tester.pumpAndSettle();
        }

        testWidgets('a tab that is opened again is a replace, with $how', (tester) async {
          await startTabs(tester, ownObservers: ownObservers);
          await open(tester, 1);
          await open(tester, 0);
          await open(tester, 1);
          expect(steps(), [
            'push page /',
            'push page /tab0',
            'push page /tab1',
            'replace page /tab0',
            'replace page /tab1',
          ]);
          final last = runtime.store.routes.last;
          expect((last.address, last.isNamed), ('/tab1', true));
          expect(runtime.socket.historyLength, 5);
          await _finish(tester);
        });

        testWidgets('a page above the tabs is no switch, with $how', (tester) async {
          await startTabs(tester, ownObservers: ownObservers);
          await open(tester, 1);
          for (final tab in [1, 0]) {
            await open(tester, tab);
            final before = steps().length;
            unawaited_(navigator.push<void>(_page('/settings')));
            await tester.pumpAndSettle();
            expect(runtime.currentRoute, '/settings');
            navigator.pop();
            await tester.pumpAndSettle();
            expect(runtime.currentRoute, '/tab$tab');
            expect(steps().sublist(before), ['push page /settings', 'pop page /settings']);
          }
          await _finish(tester);
        });

        testWidgets('a pop and a switch in one tick are two steps, with $how', (tester) async {
          await startTabs(tester, ownObservers: ownObservers);
          await open(tester, 1);
          await open(tester, 0);
          unawaited_(branches[0].currentState!.pushNamed('/item'));
          await tester.pumpAndSettle();
          final before = steps().length;
          branches[0].currentState!.pop();
          await open(tester, 1);
          expect(steps().sublist(before), ['pop page /item', 'replace page /tab1']);
          expect(runtime.currentRoute, '/tab1');
          await _finish(tester);
        });

        testWidgets('a switch while paused is followed only, with $how', (tester) async {
          await startTabs(tester, ownObservers: ownObservers);
          await open(tester, 1);
          runtime.paused = true;
          final before = steps().length;
          await open(tester, 0);
          expect(runtime.currentRoute, '/tab0');
          runtime.paused = false;
          await tester.pump();
          expect(steps().length, before);
          await _finish(tester);
        });

        testWidgets('a switch reaches an open list of the steps, with $how', (tester) async {
          await startTabs(
            tester,
            ownObservers: ownObservers,
            builder: (context, child) => Column(children: [
              Expanded(child: child!),
              AnimatedBuilder(
                animation: runtime.store,
                builder: (_, __) => Text('steps ${runtime.store.routes.length}'),
              ),
            ]),
          );
          await open(tester, 1);
          await tester.pump(const Duration(seconds: 1));
          expect(find.text('steps 3'), findsOneWidget);
          await open(tester, 0);
          // The store tells its listeners a moment later.
          await tester.pump(const Duration(milliseconds: 200));
          expect(find.text('steps 4'), findsOneWidget);
          await _finish(tester);
        });
      }

      testWidgets('is a replace with observers on the tabs only', (tester) async {
        await startTabs(tester, ownObservers: true, rootObserver: false);
        tester.state<_TabsState>(find.byType(_Tabs)).open(1);
        await tester.pumpAndSettle();
        tester.state<_TabsState>(find.byType(_Tabs)).open(0);
        await tester.pumpAndSettle();
        expect(steps(), ['push page /tab0', 'push page /tab1', 'replace page /tab0']);
        expect(runtime.currentRoute, '/tab0');
        await _finish(tester);
      });

      testWidgets('records no tab switch once the server turns routes off', (tester) async {
        await startTabs(tester, ownObservers: false);
        tester.state<_TabsState>(find.byType(_Tabs)).open(1);
        await tester.pumpAndSettle();
        final before = steps().length;
        runtime.applySettings(LogSpyRemoteSettings.parse({
          'success': true,
          'data': {
            'version': 1,
            'settings': {
              'capture': {'routes': false},
            },
          },
        })!);
        tester.state<_TabsState>(find.byType(_Tabs)).open(0);
        await tester.pumpAndSettle();
        expect(steps(), hasLength(before));
        runtime.emitRoute(LogSpyRouteEntry(
            time: DateTime(2024), operation: 'push', kind: 'page', name: 'x', address: '/x'));
        expect(steps(), hasLength(before));
        await _finish(tester);
      });

      for (final (how, tabs) in [
        ('', (int index, List<Widget> children) => IndexedStack(index: index, children: children)),
        // What IndexedStack builds since Flutter 3.50.
        (
          ', marked by ExcludeFocus',
          (int index, List<Widget> children) => Stack(children: [
                for (final (i, child) in children.indexed)
                  ExcludeFocus(excluding: i != index, child: child),
              ]),
        ),
      ]) {
        testWidgets('keeps the open tab under a page that no observer sees$how', (tester) async {
          runtime = _runtime();
          var index = 0;
          late StateSetter rebuild;
          final key = GlobalKey<NavigatorState>();
          await tester.pumpWidget(MaterialApp(
            navigatorKey: key,
            home: StatefulBuilder(builder: (_, setState) {
              rebuild = setState;
              // Every tab is built at once, so the hidden one is pushed last.
              return tabs(index, [
                for (final tab in [0, 1])
                  Navigator(
                    observers: [LogSpyNavigatorObserver()],
                    onGenerateInitialRoutes: (_, __) => [_page('/tab$tab')],
                  ),
              ]);
            }),
          ));
          await tester.pumpAndSettle();
          unawaited_(key.currentState!.push<void>(_page('/above')));
          await tester.pumpAndSettle();
          key.currentState!.pop();
          await tester.pumpAndSettle();
          expect(steps(), ['push page /tab0', 'push page /tab1']);
          expect(runtime.currentRoute, '/tab0');
          rebuild(() => index = 1);
          await tester.pumpAndSettle();
          expect(steps().last, 'replace page /tab1');
          expect(steps().length, 3);
          await _finish(tester);
        });
      }
    });

    testWidgets('has the name of its widget when it is given as a Page', (tester) async {
      runtime = _runtime();
      await tester.pumpWidget(MaterialApp(
        home: Navigator(
          observers: [LogSpyNavigatorObserver()],
          onDidRemovePage: (_) {},
          pages: const [
            MaterialPage<void>(child: _ProductPage()),
            CupertinoPage<void>(child: _ProductPage()),
            _OtherPage(child: _ProductPage()),
            MaterialPage<void>(
              key: ValueKey('/shop/product/:id'),
              name: 'product/:id',
              arguments: {'id': '240'},
              child: _ProductPage(),
            ),
          ],
        ),
      ));
      await tester.pumpAndSettle();
      expect([
        for (final e in runtime.store.routes) '${e.name} ${e.address}'.trim(),
      ], [
        '_ProductPage',
        '_ProductPage',
        '_ProductPage',
        'product/240 /shop/product/240',
      ]);
      expect(runtime.currentRoute, '/shop/product/240');
      await _finish(tester);
    });

    testWidgets('follows pages given to the navigator as a list', (tester) async {
      runtime = _runtime();
      final observer = LogSpyNavigatorObserver();
      Future<void> show(List<String> names) async {
        await tester.pumpWidget(MaterialApp(
          home: Navigator(
            observers: [observer],
            onDidRemovePage: (_) {},
            pages: [
              for (final name in names)
                MaterialPage<void>(key: ValueKey(name), name: name, child: const SizedBox()),
            ],
          ),
        ));
        await tester.pumpAndSettle();
      }

      await show(['/a']);
      expect(runtime.currentRoute, '/a');
      await show(['/b']);
      expect(runtime.currentRoute, '/b');
      await show(['/a', '/b']);
      expect(runtime.currentRoute, '/b');
      await show(['/a', '/b', '/c']);
      expect(runtime.currentRoute, '/c');
      await show(['/a']);
      expect(runtime.currentRoute, '/a');
      await _finish(tester);
    });

    testWidgets('starts again with a new navigator', (tester) async {
      runtime = _runtime();
      final observer = LogSpyNavigatorObserver();
      for (final name in ['/one', '/two']) {
        await tester.pumpWidget(MaterialApp(
          key: ValueKey(name),
          navigatorObservers: [observer],
          initialRoute: name,
          onGenerateInitialRoutes: (name) => [_page(name)],
          onGenerateRoute: (settings) => _page(settings.name),
        ));
        await tester.pumpAndSettle();
        expect(runtime.currentRoute, name);
      }
      await _finish(tester);
    });

    test('is found when LOGSPY starts after the first pages', () {
      runtime = _runtime();
      final observer = LogSpyNavigatorObserver();
      final [list, item] = [_page('/list'), _page('/item')];
      observer.didPop(item, list);
      expect(runtime.currentRoute, '/list');
      observer.didPush(item, list);
      expect(runtime.currentRoute, '/item');
      LogSpyRuntime.reset();
    });
  });
}

/// Like go_router's own: tells other observers about the steps of a navigator
/// that is not theirs.
class _Merged extends NavigatorObserver {
  _Merged(this.observers);

  final List<NavigatorObserver> observers;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    for (final o in observers) {
      o.didPush(route, previousRoute);
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    for (final o in observers) {
      o.didPop(route, previousRoute);
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    for (final o in observers) {
      o.didRemove(route, previousRoute);
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    for (final o in observers) {
      o.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    }
  }
}

/// Tabs that are built when they are first opened, and then kept, like
/// `StatefulShellRoute.indexedStack`.
class _Tabs extends StatefulWidget {
  const _Tabs({required this.builder});

  final Widget Function(int index) builder;

  @override
  State<_Tabs> createState() => _TabsState();
}

class _TabsState extends State<_Tabs> {
  int _index = 0;
  final Map<int, Widget> _built = {};

  void open(int index) => setState(() => _index = index);

  @override
  Widget build(BuildContext context) {
    _built[_index] ??= widget.builder(_index);
    return Stack(children: [
      for (final MapEntry(key: index, value: tab) in _built.entries)
        Offstage(
          key: ValueKey(index),
          offstage: index != _index,
          child: TickerMode(enabled: index == _index, child: tab),
        ),
    ]);
  }
}

class _ProductPage extends StatelessWidget {
  const _ProductPage();

  @override
  Widget build(BuildContext context) => const SizedBox();
}

class _OtherPage extends Page<void> {
  const _OtherPage({required this.child});

  final Widget child;

  @override
  Route<void> createRoute(BuildContext context) => PageRouteBuilder<void>(
        settings: this,
        pageBuilder: (_, __, ___) => child,
      );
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
