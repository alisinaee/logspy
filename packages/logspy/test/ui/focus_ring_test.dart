// With a keyboard, every control of LOGSPY shows clearly when it has the focus;
// on a touch screen buttons, switches and checkboxes get no ring.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/ui/theme.dart';
import 'package:logspy/src/ui/widgets.dart';

import 'ui_harness.dart';

Future<void> _tab(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await settle(tester);
  expect(tester.takeException(), isNull);
}

BorderSide _sideOf(WidgetTester tester, Element button) {
  final finder = find.descendant(
    of: find.byElementPredicate((e) => e == button),
    matching: find.byType(Material),
  );
  final material = tester.widget<Material>(finder.first);
  final shape = material.shape;
  return shape is OutlinedBorder ? shape.side : BorderSide.none;
}

bool _containsFocus(Element ancestor) {
  final focus = FocusManager.instance.primaryFocus?.context;
  if (focus == null) return false;
  var match = focus == ancestor;
  focus.visitAncestorElements((e) {
    if (e == ancestor) {
      match = true;
      return false;
    }
    return true;
  });
  return match;
}

List<Element> _buttonsIn(Finder root) => find
    .descendant(
      of: root,
      matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
    )
    .evaluate()
    .toList();

void _checkButtons(WidgetTester tester, Finder root, LogSpyTheme t, {required bool expectRing}) {
  final ring = BorderSide(color: t.foreground, width: 2);
  for (final element in _buttonsIn(root)) {
    final focused = _containsFocus(element);
    final side = _sideOf(tester, element);
    if (focused && expectRing) {
      expect(side, ring, reason: '${element.widget.runtimeType} should paint a focus ring');
    } else {
      expect(side, isNot(ring), reason: '${element.widget.runtimeType} should not paint a ring');
    }
  }
}

void main() {
  late FocusHighlightStrategy savedStrategy;

  setUp(() {
    savedStrategy = FocusManager.instance.highlightStrategy;
  });

  tearDown(() {
    FocusManager.instance.highlightStrategy = savedStrategy;
  });

  testWidgets('every focused button in the sheet gets a ring in traditional mode', (tester) async {
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    screen(tester, const Size(1200, 900));
    final runtime = uiRuntime();
    fill(runtime);
    runtime.recorder.add('console', {'logs': <Object>[]});
    await tester.pumpWidget(overlayApp(runtime));
    await tester.tap(button);
    await settle(tester);
    final t = themeOf(tester, sheet);

    expect(
      Theme.of(tester.element(sheet)).focusColor,
      t.foreground.withValues(alpha: 0.2),
    );

    final buttons = _buttonsIn(sheet);
    expect(buttons.length, greaterThanOrEqualTo(6));
    final visited = <Element>{};
    for (var i = 0; i < 30; i++) {
      await _tab(tester);
      _checkButtons(tester, sheet, t, expectRing: true);
      for (final b in _buttonsIn(sheet)) {
        if (_containsFocus(b)) visited.add(b);
      }
      if (visited.length == buttons.length) break;
    }
    // Every enabled button in the sheet (close icon, destructive errors button,
    // filled View logs, outlined buttons) received focus and painted the ring.
    final enabled = buttons.where((b) => (b.widget as ButtonStyleButton).enabled).toSet();
    expect(visited, containsAll(enabled));
    await finish(tester);
  });

  testWidgets('the viewer toolbar icons and close button get a ring in traditional mode',
      (tester) async {
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    screen(tester, const Size(1200, 900));
    final runtime = uiRuntime();
    fill(runtime);
    runtime.setTracking(false);
    await tester.pumpWidget(overlayApp(runtime));
    await openViewer(tester, runtime);
    final t = themeOf(tester, viewer);

    final tooltips = [
      'Close',
      'Copy all',
      'Download this tab',
      'Download all',
      'Clear all logs',
    ];
    final visitedTooltips = <String>{};
    var visitedTextButton = false;
    for (var i = 0; i < 40; i++) {
      await _tab(tester);
      _checkButtons(tester, viewer, t, expectRing: true);
      for (final tip in tooltips) {
        final el =
            find.byWidgetPredicate((w) => w is IconButton && w.tooltip == tip).evaluate().single;
        if (_containsFocus(el)) visitedTooltips.add(tip);
      }
      final startTracking = find.widgetWithText(TextButton, 'Start').evaluate().single;
      if (_containsFocus(startTracking)) visitedTextButton = true;
      if (visitedTooltips.length == tooltips.length && visitedTextButton) break;
    }
    expect(visitedTooltips, containsAll(tooltips));
    expect(visitedTextButton, isTrue);
    await finish(tester);
  });

  testWidgets('a focused button gets no ring in touch mode', (tester) async {
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
    screen(tester, const Size(1200, 900));
    final runtime = uiRuntime();
    fill(runtime);
    await tester.pumpWidget(overlayApp(runtime));
    await tester.tap(button);
    await settle(tester);
    final t = themeOf(tester, sheet);

    var hitButton = false;
    for (var i = 0; i < 15; i++) {
      await _tab(tester);
      _checkButtons(tester, sheet, t, expectRing: false);
      if (_buttonsIn(sheet).any(_containsFocus)) hitButton = true;
    }
    expect(hitButton, isTrue);

    await openViewer(tester, runtime);
    var hitIcon = false;
    for (var i = 0; i < 20; i++) {
      await _tab(tester);
      _checkButtons(tester, viewer, t, expectRing: false);
      if (_buttonsIn(viewer).any(_containsFocus)) hitIcon = true;
    }
    expect(hitIcon, isTrue);
    await finish(tester);
  });

  for (final keyboard in [true, false]) {
    testWidgets(
        'switches and checkboxes ${keyboard ? 'get a ring with a keyboard' : 'get no ring on touch'}',
        (tester) async {
      FocusManager.instance.highlightStrategy =
          keyboard ? FocusHighlightStrategy.alwaysTraditional : FocusHighlightStrategy.alwaysTouch;
      final t = LogSpyTheme.dark();
      final data = buildLogSpyThemeData(t);
      final ring = BorderSide(color: t.foreground, width: 2);
      final line = t.border.withValues(alpha: 0.5);
      final box = BorderSide(color: t.mutedForeground, width: 1.5);
      final side = data.checkboxTheme.side! as WidgetStateBorderSide;
      const focused = {WidgetState.focused};
      const ticked = {WidgetState.focused, WidgetState.selected};

      final switches = data.switchTheme;
      expect(switches.trackOutlineColor!.resolve(focused), keyboard ? t.foreground : line);
      expect(switches.trackOutlineWidth!.resolve(focused), keyboard ? 2 : null);
      expect(switches.trackOutlineColor!.resolve({}), line);
      expect(switches.trackOutlineWidth!.resolve({}), isNull);

      expect(side.resolve(focused), keyboard ? ring : box);
      expect(side.resolve(ticked), keyboard ? ring : null);
      expect(side.resolve({}), box);
      expect(side.resolve({WidgetState.selected}), isNull);
    });
  }
}
