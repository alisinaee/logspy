// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/config.dart';
import '../core/runtime.dart';
import '../format/redact_body.dart';
import '../format/scrubber.dart';
import '../format/text.dart';
import '../model/entries.dart';

/// Records navigation for the panel's Routing tab and the on-device viewer.
///
/// Add `LogSpy.navigatorObserver` to your app's navigator observers (for
/// go_router: `GoRouter(observers: [...])`). A navigator observer can serve
/// one navigator only; use `LogSpy.createNavigatorObserver()` for nested
/// navigators.
class LogSpyNavigatorObserver extends NavigatorObserver {
  // From version 17, go_router tells the observers of the router about the
  // navigators of its shells too. So one step can come from two observers, and
  // an observer hears of navigators that are not its own.
  static final Expando<Set<String>> _recorded = Expando('LOGSPY steps');

  // For routes that are in no navigator.
  final _Stack _loose = _Stack(null);

  void _record(
    String operation,
    Route<dynamic>? route,
    void Function(_Stack stack, Route<dynamic> route) follow,
  ) {
    final runtime = LogSpyRuntime.instance;
    if (runtime == null || route == null || !runtime.capture.routes) return;
    runtime.onBindingReady();
    runtime.safely(() {
      // A route is pushed, popped, removed or put in place once.
      if (!(_recorded[route] ??= {}).add(operation)) return;
      final owner = route.navigator ?? navigator;
      final stack = owner == null ? _loose : _Stack.of(owner);
      follow(stack, route);
      stack.step = ++_Stack._steps;
      var page = _loose.page;
      if (owner != null) {
        final onDisplay = _Stack.onDisplay();
        _Stack._shown = onDisplay?.topPage;
        _Stack._stepped = route;
        page = onDisplay?.page;
      }
      runtime.emitRoute(_entry(operation, route), page: page);
    });
  }

  static LogSpyRouteEntry _entry(String operation, Route<dynamic> route) => LogSpyRouteEntry(
        time: DateTime.now(),
        operation: operation,
        kind: kindOf(route),
        name: nameOf(route),
        isNamed: isNamed(route),
        address: addressOf(route),
      );

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _record('push', route, (stack, route) {
        // LOGSPY was started after the one below was pushed.
        if (previousRoute != null && !stack.has(previousRoute)) stack.routes.add(previousRoute);
        // With nothing below it, it is the lowest.
        final below = previousRoute == null ? -1 : stack.routes.indexOf(previousRoute);
        stack.routes.insert(below + 1, route);
      });

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _record('pop', route, (stack, route) => stack.leave(route, previousRoute));

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _record('remove', route, (stack, route) => stack.leave(route, previousRoute));

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _record('replace', newRoute, (stack, route) {
        final index = oldRoute == null ? -1 : stack.routes.indexOf(oldRoute);
        index < 0 ? stack.routes.add(route) : stack.routes[index] = route;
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

  /// The route's name, or what is known in place of one: the widget of a
  /// [Page], or a class of the app. Otherwise `Unnamed page` and the like.
  static String nameOf(Route<dynamic> route) => _nameOf(route) ?? 'Unnamed ${kindOf(route)}';

  /// Whether [nameOf] has more to say than the kind of route.
  static bool isNamed(Route<dynamic> route) => _nameOf(route) != null;

  static String? _nameOf(Route<dynamic> route) {
    final settings = route.settings;
    final name = settings.name;
    if (name != null && name.isNotEmpty) {
      return wellFormed(_redactRoute(_filled(name, settings.arguments)));
    }
    if (!_classesHaveNames) return null;
    final widget = _childOf(settings);
    if (widget != null && widget is! Builder) return '${widget.runtimeType}';
    final type = _typeOf(route);
    return _commonRoutes.contains(type) ? null : type;
  }

  // Not in a minified or obfuscated build.
  static final bool _classesHaveNames = '$NavigatorObserver' == 'NavigatorObserver';

  static const Set<String> _commonRoutes = {
    'MaterialPageRoute',
    'CupertinoPageRoute',
    'PageRouteBuilder',
    '_PageBasedMaterialPageRoute',
    '_PageBasedCupertinoPageRoute',
    '_CustomTransitionPageRoute',
    'DialogRoute',
    'RawDialogRoute',
    'CupertinoDialogRoute',
    'ModalBottomSheetRoute',
    'CupertinoModalPopupRoute',
    'CupertinoSheetRoute',
  };

  static Widget? _childOf(RouteSettings settings) {
    if (settings is MaterialPage) return settings.child;
    if (settings is CupertinoPage) return settings.child;
    if (settings is! Page) return null;
    // Pages of the app and of routers have it too, as a rule.
    try {
      // ignore: avoid_dynamic_calls
      final Object? child = (settings as dynamic).child;
      return child is Widget ? child : null;
    } catch (_) {
      return null;
    }
  }

  /// The route's path, when its name or the key of its [Page] looks like one.
  static String addressOf(Route<dynamic> route) {
    final settings = route.settings;
    var path = settings.name ?? '';
    if (!path.startsWith('/') && settings is Page) {
      // go_router: the name is that of the last part, the key is the full path.
      if (settings.key case ValueKey<String>(:final value)) path = value;
    }
    return path.startsWith('/') ? wellFormed(_redactRoute(_filled(path, settings.arguments))) : '';
  }

  static final LogSpyScrubber _defaults = LogSpyScrubber(const LogSpyCapture());

  static String _redactRoute(String value) =>
      (LogSpyRuntime.instance?.scrubber ?? _defaults).text(value);

  // As go_router writes a parameter: `:id`, or with a pattern `:id(\d+)`.
  static final RegExp _parameter = RegExp(r':(\w+)(\((?:\\.|[^\\()])+\))?');

  // `product/:id` with the id, which go_router passes along as an argument.
  static String _filled(String path, Object? arguments) {
    if (arguments is! Map || !path.contains(':')) return path;
    final secret = SecretNames(
      LogSpyRuntime.instance?.capture.redactQueryParams ?? const {},
    );
    return path.replaceAllMapped(_parameter, (m) {
      final value = arguments[m[1]];
      if (value == null) return m[0]!;
      return secret.contains(m[1]!) ? redacted : '$value';
    });
  }
}

/// The routes of one navigator, bottom first. One step alone does not say which
/// page is on top after it: the route below a popped page can be a dialog, and
/// a route can be removed or replaced below the top.
class _Stack {
  _Stack(this.navigator);

  static final Map<NavigatorState, _Stack> _all = Map.identity();
  static int _steps = 0;
  static bool _watching = false;

  // The page on display after the last step or frame, and the route of a step
  // since that frame. They tell a switch of tabs from a step that an observer
  // has recorded.
  static Route<dynamic>? _shown;
  static Route<dynamic>? _stepped;

  final NavigatorState? navigator;
  final List<Route<dynamic>> routes = [];

  /// The navigator around this one, and the route in it that has this one.
  _Stack? parent;
  Route<dynamic>? holder;

  /// The number of its last step.
  int step = 0;

  static _Stack of(NavigatorState navigator) {
    final known = _all[navigator];
    if (known != null) return known;
    final stack = _Stack(navigator);
    var outer = navigator.context.findAncestorStateOfType<NavigatorState>();
    while (outer != null && !_all.containsKey(outer)) {
      outer = outer.context.findAncestorStateOfType<NavigatorState>();
    }
    stack.parent = _all[outer];
    stack.holder = stack.parent?.routes.lastOrNull;
    _all[navigator] = stack;
    // Tabs can have observers of their own and none around them.
    if (_all.length > 1) _watch();
    return stack;
  }

  bool has(Route<dynamic> route) => routes.contains(route);

  void leave(Route<dynamic> route, Route<dynamic>? below) {
    routes.remove(route);
    if (below != null && !has(below)) routes.insert(0, below);
  }

  int get _topIndex => routes.lastIndexWhere((r) => LogSpyNavigatorObserver.kindOf(r) == 'page');

  /// The route of the page on top, below any dialogs and sheets.
  Route<dynamic>? get topPage {
    final index = _topIndex;
    return index < 0 ? null : routes[index];
  }

  /// The address or name of [topPage].
  String? get page {
    final route = topPage;
    if (route == null) return null;
    final address = LogSpyNavigatorObserver.addressOf(route);
    return address.isNotEmpty ? address : LogSpyNavigatorObserver.nameOf(route);
  }

  // Whether [route] is the page on top, or a dialog or sheet above it.
  bool _shows(Route<dynamic>? route) => route == null || routes.indexOf(route) >= _topIndex;

  // Whether nothing around this navigator hides it. Tabs that are not open are
  // kept in the tree like that.
  bool get _isOpen {
    var open = true;
    try {
      navigator!.context.visitAncestorElements((element) {
        if (element is StatefulElement && identical(element.state, parent?.navigator)) return false;
        open = switch (element.widget) {
          TickerMode(:final enabled) => enabled,
          Offstage(:final offstage) => !offstage,
          Visibility(:final visible) => visible,
          // All that IndexedStack puts around a hidden child since Flutter 3.50.
          ExcludeFocus(:final excluding) => !excluding,
          _ => true,
        };
        return open;
      });
    } catch (_) {
      // A navigator that is being taken out of the tree cannot be asked. It is
      // still counted as mounted while the one that takes its place pushes.
      return false;
    }
    return open;
  }

  // Drops the navigators that are gone, and with the last one the routes.
  static void _prune() {
    _all.removeWhere((navigator, _) => !navigator.mounted);
    if (_all.isEmpty) _shown = _stepped = null;
  }

  /// The navigator with the page the user sees: the innermost one.
  static _Stack? onDisplay() {
    _prune();
    _Stack? at;
    while (true) {
      _Stack? next;
      var nextIsOpen = false;
      for (final stack in _all.values) {
        if (!identical(stack.parent, at) || stack._topIndex < 0) continue;
        if (at != null && !at._shows(stack.holder)) continue;
        final isOpen = stack._isOpen;
        // Side by side, the one that was used last.
        if (next == null || (isOpen == nextIsOpen ? stack.step > next.step : isOpen)) {
          next = stack;
          nextIsOpen = isOpen;
        }
      }
      if (next == null) return at;
      at = next;
    }
  }

  // Going to a tab that is still there opens no page, so no observer hears of
  // it. It takes a frame, though.
  static void _watch() {
    if (_watching) return;
    _watching = true;
    WidgetsBinding.instance
      ..addPersistentFrameCallback(_look)
      // The frame that is being built does not run the one above, and there may
      // be no other before the next switch.
      ..addPostFrameCallback(_look);
  }

  // The listeners of the store are told by a timer, so a step can be added
  // while the frame is still being made.
  static void _look(Duration _) {
    final runtime = LogSpyRuntime.instance;
    if (runtime == null) return;
    runtime.safely(() {
      _prune();
      if (_all.length < 2) return;
      final stack = onDisplay();
      final route = stack?.topPage;
      if (stack == null || route == null) return;
      final switched = _shown != null && !identical(route, _shown) && !identical(route, _stepped);
      _shown = route;
      _stepped = null;
      // Being shown counts as used. While a page hides all tabs, this is what
      // tells which of them was open.
      stack.step = ++_steps;
      // Also without a switch: the settings of a page can change.
      if (switched && runtime.capture.routes) {
        runtime.emitRoute(LogSpyNavigatorObserver._entry('replace', route), page: stack.page);
      } else if (runtime.capture.routes) {
        runtime.currentRoute = stack.page!;
      }
    });
  }
}
