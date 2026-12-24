// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/runtime.dart';
import '../format/text.dart';
import '../model/entries.dart';

/// Records navigation for the panel's Routing tab and the on-device viewer.
///
/// Add `LogSpy.navigatorObserver` to your app's navigator observers (for
/// go_router: `GoRouter(observers: [...])`). A navigator observer can serve
/// one navigator only; use `LogSpy.createNavigatorObserver()` for nested
/// navigators.
class LogSpyNavigatorObserver extends NavigatorObserver {
  void _record(String operation, Route<dynamic>? route) {
    final runtime = LogSpyRuntime.instance;
    if (runtime == null || route == null || !runtime.config.capture.routes) return;
    runtime.onBindingReady();
    runtime.safely(() {
      runtime.emitRoute(LogSpyRouteEntry(
        time: DateTime.now(),
        operation: operation,
        kind: kindOf(route),
        name: nameOf(route),
        address: addressOf(route),
      ));
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _record('push', route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _record('pop', route);
    final runtime = LogSpyRuntime.instance;
    if (runtime != null && previousRoute != null && kindOf(previousRoute) == 'page') {
      final address = addressOf(previousRoute);
      runtime.currentRoute = address.isNotEmpty ? address : nameOf(previousRoute);
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _record('replace', newRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _record('remove', route);

  /// `page`, `dialog` or `sheet`.
  static String kindOf(Route<dynamic> route) {
    final type = route.runtimeType.toString().toLowerCase();
    if (type.contains('sheet') || type.contains('bottom')) return 'sheet';
    if (route is PopupRoute || type.contains('dialog')) return 'dialog';
    return 'page';
  }

  /// The route name, or its type when unnamed.
  static String nameOf(Route<dynamic> route) {
    final name = route.settings.name;
    if (name != null && name.isNotEmpty) return wellFormed(name);
    return route.runtimeType.toString().replaceAll(RegExp(r'<.*>'), '');
  }

  /// The route's path, when the name looks like one.
  static String addressOf(Route<dynamic> route) {
    final name = route.settings.name ?? '';
    return name.startsWith('/') ? wellFormed(name) : '';
  }
}
