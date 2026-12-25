// Web-only interactive postMessage bridge for the LOGSPY browser demo tour.
// Uses `package:web` and `dart:js_interop` (never `dart:html`).
import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import 'demo_actions.dart';
import 'demo_targets.dart';

bool _initialized = false;
bool _hoverAdded = false;
int _nextPointerId = 900100;
const int _hoverPointerId = 900001;

void initDemoBridge() {
  if (_initialized) return;
  _initialized = true;

  web.window.addEventListener(
    'message',
    ((web.Event rawEvent) {
      final event = rawEvent as web.MessageEvent;
      if (event.origin != web.window.location.origin) return;
      final dartData = event.data.dartify();
      if (dartData is! Map) return;
      if (dartData['type'] != 'logspy-demo-cmd') return;
      final id = dartData['id'];
      final action = dartData['action'];
      if (id is! String || action is! String) return;
      unawaited(_handleCommand(id, action, dartData));
    }).toJS,
  );
}

void _reply(String id, Map<String, Object?> extra) {
  final parent = web.window.parent;
  if (parent == null || parent == web.window) return;
  final payload = <String, Object?>{
    'type': 'logspy-demo-reply',
    'id': id,
    ...extra,
  };
  parent.postMessage(payload.jsify(), web.window.location.origin.toJS);
}

Future<void> _handleCommand(
  String id,
  String action,
  Map<Object?, Object?> cmd,
) async {
  try {
    switch (action) {
      case 'prepare_target':
        await _prepareTarget(id, cmd['target'] as String? ?? '');
      case 'hover':
        _dispatchHover(
          (cmd['x'] as num?)?.toDouble() ?? 0,
          (cmd['y'] as num?)?.toDouble() ?? 0,
        );
        _reply(id, const {'ok': true});
      case 'tap':
        await _dispatchTap(
          (cmd['x'] as num?)?.toDouble() ?? 0,
          (cmd['y'] as num?)?.toDouble() ?? 0,
        );
        _reply(id, const {'ok': true});
      case 'type':
        final target = cmd['target'] as String? ?? '';
        final text = cmd['text'] as String? ?? '';
        DemoTargets.writeText(target, text);
        await WidgetsBinding.instance.endOfFrame;
        _reply(id, const {'ok': true});
      case 'reset_home':
        await _resetHome((cmd['tab'] as num?)?.toInt());
        _reply(id, const {'ok': true});
      default:
        _reply(id, {'ok': false, 'error': 'Unknown action: $action'});
    }
  } catch (err) {
    _reply(id, {'ok': false, 'error': err.toString()});
  }
}

Future<void> _prepareTarget(String id, String target) async {
  final ctx = DemoTargets.contextOf(target);
  if (ctx == null) {
    _reply(id, const {'ok': false});
    return;
  }

  // Smoothly scroll off-screen targets inside ListView/SingleChildScrollView.
  if (target != 'viewer.bubble' && !target.startsWith('nav.')) {
    try {
      if (Scrollable.maybeOf(ctx) != null) {
        await Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 340),
          curve: Curves.easeOutCubic,
          alignment: 0.45,
        );
      }
    } catch (_) {
      // Ignore if target is outside a Scrollable.
    }
  }

  await WidgetsBinding.instance.endOfFrame;
  await Future<void>.delayed(const Duration(milliseconds: 50));

  final found = DemoTargets.findRect(target);
  if (found == null) {
    _reply(id, const {'ok': false});
    return;
  }
  final (rect, viewport) = found;
  _reply(id, {
    'ok': true,
    'rect': {
      'left': rect.left,
      'top': rect.top,
      'width': rect.width,
      'height': rect.height,
    },
    'viewport': {
      'width': viewport.width,
      'height': viewport.height,
    },
    'value': DemoTargets.readText(target),
  });
}

void _dispatchHover(double x, double y) {
  final pos = Offset(x, y);
  if (!_hoverAdded) {
    _hoverAdded = true;
    GestureBinding.instance.handlePointerEvent(
      PointerAddedEvent(
        pointer: _hoverPointerId,
        kind: PointerDeviceKind.mouse,
        position: pos,
      ),
    );
  }
  GestureBinding.instance.handlePointerEvent(
    PointerHoverEvent(
      pointer: _hoverPointerId,
      kind: PointerDeviceKind.mouse,
      position: pos,
    ),
  );
}

Future<void> _dispatchTap(double x, double y) async {
  final pointer = _nextPointerId++;
  final pos = Offset(x, y);
  GestureBinding.instance.handlePointerEvent(
    PointerAddedEvent(
      pointer: pointer,
      kind: PointerDeviceKind.touch,
      position: pos,
    ),
  );
  GestureBinding.instance.handlePointerEvent(
    PointerDownEvent(
      pointer: pointer,
      kind: PointerDeviceKind.touch,
      position: pos,
    ),
  );
  await Future<void>.delayed(const Duration(milliseconds: 110));
  GestureBinding.instance.handlePointerEvent(
    PointerUpEvent(
      pointer: pointer,
      kind: PointerDeviceKind.touch,
      position: pos,
    ),
  );
  GestureBinding.instance.handlePointerEvent(
    PointerRemovedEvent(
      pointer: pointer,
      kind: PointerDeviceKind.touch,
      position: pos,
    ),
  );
  await WidgetsBinding.instance.endOfFrame;
}

Future<void> _resetHome(int? tab) async {
  final nav = rootNavigator.currentState;
  if (nav != null) {
    nav.popUntil((route) => route.isFirst);
  }
  if (tab != null) {
    demoHomeTab.value = tab.clamp(0, 3);
  }
  await WidgetsBinding.instance.endOfFrame;
  await Future<void>.delayed(const Duration(milliseconds: 80));
}
