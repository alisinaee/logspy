// Registry of live widget targets exposed to the interactive web demo tour.
// Allows `demo_bridge_web.dart` to scroll widgets into view, read their exact
// logical bounds, and type directly into real Flutter text fields.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'client.dart';

/// Shared active tab index for `HomePage` so both user taps and demo resets
/// stay synchronized.
final ValueNotifier<int> demoHomeTab = ValueNotifier<int>(demoInitialTab());

/// Named widget bounds and interactive text-field hooks for the demo tour.
abstract final class DemoTargets {
  static final Map<String, GlobalKey> _keys = <String, GlobalKey>{};
  static final Map<String, ValueChanged<String>> _textSetters = <String, ValueChanged<String>>{};
  static final Map<String, String Function()> _textGetters = <String, String Function()>{};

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
    if (name == 'viewer.upload.note') {
      final note = contextOf(name)?.widget;
      if (note is EditableText) note.controller.text = value;
      return;
    }
    _textSetters[name]?.call(value);
  }

  static String? readText(String name) => _textGetters[name]?.call();

  /// Returns the live [BuildContext] for a named target, when mounted.
  static BuildContext? contextOf(String name) {
    if (name == 'viewer.bubble') {
      return _findFloatingButtonElement();
    }
    if (name.startsWith('viewer.upload')) return _findUploadElement(name);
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

  /// Closes the LOGSPY viewer and its sheets, which cover the app and would
  /// take its taps. Does what the Back button does, one step at a time.
  static Future<void> closeLogSpy() async {
    for (var step = 0; step < 5; step++) {
      final front = _findByKey('logspy-front');
      if (front == null) return;
      Actions.maybeInvoke(front, const DismissIntent());
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  static Element? _findByKey(String name) {
    final key = ValueKey<String>(name);
    final root = WidgetsBinding.instance.rootElement;
    return root == null ? null : _findIn(root, (widget) => widget.key == key);
  }

  static Element? _findIn(Element root, bool Function(Widget widget) test) {
    Element? found;
    void visit(Element element) {
      if (found != null) return;
      if (test(element.widget)) {
        found = element;
        return;
      }
      element.visitChildren(visit);
    }

    root.visitChildren(visit);
    return found;
  }

  /// The upload targets inside LOGSPY's own sheets: the menu button, the
  /// required note and the send button.
  static Element? _findUploadElement(String name) {
    final sheet = _findByKey(name == 'viewer.upload' ? 'logspy-connection' : 'logspy-upload');
    if (sheet == null) return null;
    if (name == 'viewer.upload.send') return _findIn(sheet, (w) => w is FilledButton);
    if (name == 'viewer.upload.note') {
      // The title field has one line, the note has more.
      return _findIn(sheet, (w) => w is EditableText && w.maxLines != 1);
    }
    final icon = _findIn(sheet, (w) => w is Icon && w.icon == Icons.cloud_upload_outlined);
    Element? button;
    icon?.visitAncestorElements((ancestor) {
      if (ancestor.widget is! ButtonStyleButton) return true;
      button = ancestor;
      return false;
    });
    return button;
  }

  /// Minification-safe lookup for the floating LS button via the status dot's
  /// stable key, walking up to the circular shell.
  static Element? _findFloatingButtonElement() {
    final dot = _findByKey('logspy-status-dot');
    if (dot == null) return null;

    Element? button;
    dot.visitAncestorElements((ancestor) {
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
