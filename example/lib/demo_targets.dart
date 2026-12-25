// Registry of live widget targets exposed to the interactive web demo tour.
// Allows `demo_bridge_web.dart` to scroll widgets into view, read their exact
// logical bounds, and type directly into real Flutter text fields.
import 'package:flutter/widgets.dart';

import 'client.dart';

/// Shared active tab index for `HomePage` so both user taps and demo resets
/// stay synchronized.
final ValueNotifier<int> demoHomeTab = ValueNotifier<int>(demoInitialTab());

/// Named widget bounds and interactive text-field hooks for the demo tour.
abstract final class DemoTargets {
  static final Map<String, GlobalKey> _keys = <String, GlobalKey>{};
  static final Map<String, ValueChanged<String>> _textSetters =
      <String, ValueChanged<String>>{};
  static final Map<String, String Function()> _textGetters =
      <String, String Function()>{};

  static GlobalKey key(String name) =>
      _keys.putIfAbsent(name, () => GlobalKey(debugLabel: 'demo:$name'));

  static void registerTextField(
    String name,
    ValueChanged<String> setter,
    String Function() getter,
  ) {
    _textSetters[name] = setter;
    _textGetters[name] = getter;
  }

  static void unregisterTextField(String name) {
    _textSetters.remove(name);
    _textGetters.remove(name);
  }

  static void writeText(String name, String value) {
    _textSetters[name]?.call(value);
  }

  static String? readText(String name) => _textGetters[name]?.call();

  /// Returns the live [BuildContext] for a named target, when mounted.
  static BuildContext? contextOf(String name) {
    if (name == 'viewer.bubble') {
      return _findFloatingButtonElement();
    }
    final ctx = _keys[name]?.currentContext;
    if (ctx == null || !ctx.mounted) return null;
    return ctx;
  }

  /// Returns the target's exact logical [Rect] and viewport [Size], or null.
  static (Rect rect, Size viewport)? findRect(String name) {
    final ctx = contextOf(name);
    if (ctx == null) return null;

    final ro = ctx.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) return null;
    final offset = ro.localToGlobal(Offset.zero);
    final size = ro.size;
    if (size.width <= 0 || size.height <= 0) return null;

    final viewport = MediaQuery.maybeSizeOf(ctx) ?? _implicitViewportSize();
    if (viewport == null || viewport.width <= 0 || viewport.height <= 0) {
      return null;
    }
    return (offset & size, viewport);
  }

  static Size? _implicitViewportSize() {
    final view = WidgetsBinding.instance.platformDispatcher.implicitView;
    if (view == null || view.devicePixelRatio <= 0) return null;
    return view.physicalSize / view.devicePixelRatio;
  }

  /// Minification-safe lookup for the floating LS button via the status dot's
  /// stable `ValueKey('logspy-status-dot')`, walking up to the circular shell.
  static Element? _findFloatingButtonElement() {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return null;
    Element? dot;
    const dotKey = ValueKey<String>('logspy-status-dot');
    void visit(Element element) {
      if (dot != null) return;
      if (element.widget.key == dotKey) {
        dot = element;
        return;
      }
      element.visitChildren(visit);
    }

    visit(root);
    if (dot == null) return null;

    Element? button;
    dot!.visitAncestorElements((ancestor) {
      final ro = ancestor.renderObject;
      if (ro is RenderBox && ro.attached && ro.hasSize) {
        final s = ro.size;
        if (s.width >= 36 && s.width <= 96 && (s.width - s.height).abs() <= 4) {
          button = ancestor;
          return false;
        }
      }
      return true;
    });
    return button ?? dot;
  }
}
