import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/ui/overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

LogSpyRuntime _runtime() =>
    LogSpyRuntime.forTest(const LogSpyConfig(enabled: true, server: 'localhost:1'));

final _button = find.byKey(const ValueKey('logspy-button'));
final _viewer = find.byKey(const ValueKey('logspy-viewer'));
final _sheet = find.byKey(const ValueKey('logspy-connection'));

Future<void> _pump(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

Future<bool> _back(WidgetTester tester) async {
  final handled = await tester.binding.handlePopRoute();
  await _pump(tester);
  return handled;
}

Future<void> _openViewer(WidgetTester tester, LogSpyRuntime runtime) async {
  runtime.openViewerRequests.value++;
  await _pump(tester);
}

Future<void> _push(WidgetTester tester, GlobalKey<NavigatorState> nav, {bool canPop = true}) async {
  unawaited(nav.currentState!.push<void>(MaterialPageRoute(
    builder: (_) => PopScope(canPop: canPop, child: const Scaffold(body: Text('Second page'))),
  )));
  await _pump(tester);
}

Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

class _Delegate extends RouterDelegate<Object>
    with ChangeNotifier, PopNavigatorRouterDelegateMixin<Object> {
  @override
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) => Navigator(
        key: navigatorKey,
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('First page')),
        ),
      );

  @override
  Future<void> setNewRoutePath(Object configuration) async {}
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<GlobalKey<NavigatorState>> app(WidgetTester tester, LogSpyRuntime runtime) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: nav,
      builder: (context, child) => LogSpyOverlay(runtime: runtime, child: child!),
      home: const Scaffold(body: Text('First page')),
    ));
    await _pump(tester);
    return nav;
  }

  testWidgets('back closes the viewer before the app page', (tester) async {
    final runtime = _runtime();
    final nav = await app(tester, runtime);
    await _push(tester, nav);
    await _openViewer(tester, runtime);
    expect(_viewer, findsOneWidget);

    await _back(tester);
    expect(_viewer, findsNothing);
    expect(find.text('Second page'), findsOneWidget);

    await _back(tester);
    expect(find.text('Second page'), findsNothing);
    expect(find.text('First page'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('back closes an open sheet before the app page', (tester) async {
    final runtime = _runtime();
    final nav = await app(tester, runtime);
    await _push(tester, nav);
    await tester.tap(_button);
    await _pump(tester);
    expect(_sheet, findsOneWidget);

    await _back(tester);
    expect(_sheet, findsNothing);
    expect(find.text('Second page'), findsOneWidget);
    await _back(tester);
    expect(find.text('Second page'), findsNothing);
    await _finish(tester);
  });

  testWidgets('a page that refuses to pop does not block the viewer', (tester) async {
    final runtime = _runtime();
    final nav = await app(tester, runtime);
    await _push(tester, nav, canPop: false);
    await _openViewer(tester, runtime);

    await _back(tester);
    expect(_viewer, findsNothing);
    await _back(tester);
    expect(find.text('Second page'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('MaterialApp.router', (tester) async {
    final runtime = _runtime();
    final delegate = _Delegate();
    await tester.pumpWidget(MaterialApp.router(
      routerDelegate: delegate,
      builder: (context, child) => LogSpyOverlay(runtime: runtime, child: child!),
    ));
    await _pump(tester);
    await _push(tester, delegate.navigatorKey);
    await _openViewer(tester, runtime);

    await _back(tester);
    expect(_viewer, findsNothing);
    expect(find.text('Second page'), findsOneWidget);
    await _back(tester);
    expect(find.text('Second page'), findsNothing);
    expect(find.text('First page'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('removing the overlay leaves the app back button working', (tester) async {
    final runtime = _runtime();
    final nav = GlobalKey<NavigatorState>();
    Widget build({required bool overlay}) => MaterialApp(
          navigatorKey: nav,
          builder: (context, child) =>
              overlay ? LogSpyOverlay(runtime: runtime, child: child!) : child!,
          home: const Scaffold(body: Text('First page')),
        );
    await tester.pumpWidget(build(overlay: true));
    await _pump(tester);
    await tester.pumpWidget(build(overlay: false));
    await _pump(tester);
    await _push(tester, nav);
    expect(await _back(tester), isTrue);
    expect(find.text('Second page'), findsNothing);
    await _finish(tester);
  });

  testWidgets('opening a layer tells the platform that back is handled', (tester) async {
    final runtime = _runtime();
    final seen = <bool>[];
    await tester.pumpWidget(MaterialApp(
      onNavigationNotification: (n) {
        seen.add(n.canHandlePop);
        return true;
      },
      builder: (context, child) => LogSpyOverlay(runtime: runtime, child: child!),
      home: const Scaffold(body: Text('First page')),
    ));
    await _pump(tester);

    seen.clear();
    await tester.tap(_button);
    await _pump(tester);
    expect(seen, contains(true), reason: 'sheet');

    await _back(tester);
    seen.clear();
    await _openViewer(tester, runtime);
    expect(seen, contains(true), reason: 'viewer');
    await _finish(tester);
  });
}
