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
  // The routes of the navigator, bottom first. One step alone does not say
  // which page is on top after it: the route below a popped page can be a
  // dialog, and a route can be removed or replaced below the top.
  final List<_Known> _routes = [];
  NavigatorState? _followed;

  void _record(String operation, Route<dynamic>? route, void Function(Route<dynamic>) follow) {
    final runtime = LogSpyRuntime.instance;
    if (runtime == null || route == null || !runtime.config.capture.routes) return;
    runtime.onBindingReady();
    runtime.safely(() {
      if (!identical(navigator, _followed)) {
        // The app has built a new navigator with the same observer.
        _followed = navigator;
        _routes.clear();
      }
      final before = _page;
      // A navigator inside the page may have gone on to a page of its own.
      if (runtime.currentRoute.isNotEmpty) before?.shown = runtime.currentRoute;
      follow(route);
      final after = _page;
      runtime.emitRoute(
        LogSpyRouteEntry(
          time: DateTime.now(),
          operation: operation,
          kind: kindOf(route),
          name: nameOf(route),
          address: addressOf(route),
        ),
        page: identical(before, after) ? null : after?.label,
      );
    });
  }

  // The page on top, below any dialogs and sheets.
  _Known? get _page {
    for (final known in _routes.reversed) {
      if (kindOf(known.route) == 'page') return known;
    }
    return null;
  }

  int _indexOf(Route<dynamic>? route) => _routes.indexWhere((k) => identical(k.route, route));

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _record('push', route, (route) {
        if (previousRoute != null && _indexOf(previousRoute) < 0) {
          // LOGSPY was started after this one was pushed.
          _routes.add(_Known(previousRoute));
        }
        // With nothing below it, it is the lowest.
        _routes.insert(_indexOf(previousRoute) + 1, _Known(route));
      });

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _record('pop', route, (route) => _leave(route, previousRoute));

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _record('remove', route, (route) => _leave(route, previousRoute));

  void _leave(Route<dynamic> route, Route<dynamic>? below) {
    _routes.removeWhere((k) => identical(k.route, route));
    if (below != null && _indexOf(below) < 0) _routes.insert(0, _Known(below));
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _record('replace', newRoute, (route) {
        final index = _indexOf(oldRoute);
        index < 0 ? _routes.add(_Known(route)) : _routes[index] = _Known(route);
      });

  /// `page`, `dialog` or `sheet`.
  static String kindOf(Route<dynamic> route) {
    final type = _typeOf(route).toLowerCase();
    if (route is ModalBottomSheetRoute ||
        type.contains('sheet') ||
        (route is! PageRoute && type.contains('bottom'))) {
      return 'sheet';
    }
    if (route is PopupRoute || type.contains('dialog')) return 'dialog';
    return 'page';
  }

  // Without the type of its result: a `MaterialPageRoute<DialogResult>` is a
  // page.
  static String _typeOf(Route<dynamic> route) =>
      route.runtimeType.toString().replaceAll(RegExp('<.*>'), '');

  /// The route name, or its type when unnamed.
  static String nameOf(Route<dynamic> route) {
    final name = route.settings.name;
    if (name != null && name.isNotEmpty) return wellFormed(name);
    return _typeOf(route);
  }

  /// The route's path, when the name looks like one.
  static String addressOf(Route<dynamic> route) {
    final name = route.settings.name ?? '';
    return name.startsWith('/') ? wellFormed(name) : '';
  }
}

class _Known {
  _Known(this.route);

  final Route<dynamic> route;

  /// What the app was showing when something else came on top of this page.
  String? shown;

  String get label {
    if (shown case final page?) return page;
    final address = LogSpyNavigatorObserver.addressOf(route);
    return address.isNotEmpty ? address : LogSpyNavigatorObserver.nameOf(route);
  }
}
