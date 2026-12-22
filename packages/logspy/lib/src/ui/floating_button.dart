import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../transport/socket.dart';
import 'widgets.dart';

/// The draggable LOGSPY button. Snaps to the left or right edge and
/// remembers where it was left.
class LogSpyFloatingButton extends StatefulWidget {
  /// Creates the button.
  const LogSpyFloatingButton({super.key});

  /// SharedPreferences key for the position.
  static const String prefsKey = 'logspy.button.v1';

  @override
  State<LogSpyFloatingButton> createState() => _LogSpyFloatingButtonState();
}

class _LogSpyFloatingButtonState extends State<LogSpyFloatingButton> {
  static const double _size = 52;
  static const double _margin = 8;

  bool _left = false;
  double _yFraction = 0.7;
  Offset? _drag;
  Offset _current = Offset.zero;
  Rect _bounds = Rect.zero;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(LogSpyFloatingButton.prefsKey);
      if (raw == null) return;
      final json = jsonDecode(raw);
      if (json is! Map) return;
      final y = json['y'];
      if (!mounted) return;
      setState(() {
        _left = json['left'] == true;
        if (y is num) _yFraction = y.toDouble().clamp(0.0, 1.0);
      });
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        LogSpyFloatingButton.prefsKey,
        jsonEncode({'left': _left, 'y': _yFraction}),
      );
    } catch (_) {}
  }

  Offset _clamp(Offset o) => Offset(
        o.dx.clamp(_bounds.left, _bounds.right),
        o.dy.clamp(_bounds.top, _bounds.bottom),
      );

  void _end() {
    final drag = _drag;
    if (drag == null) return;
    final width = _bounds.right + _bounds.left + _size;
    final centre = drag.dx + _size / 2;
    final span = _bounds.bottom - _bounds.top;
    setState(() {
      _left = centre < width / 2;
      _yFraction = span <= 0 ? 0.5 : ((drag.dy - _bounds.top) / span).clamp(0.0, 1.0);
      _drag = null;
    });
    unawaited(_save());
  }

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final runtime = context.runtime;
    final ui = context.ui;
    final pad = MediaQuery.paddingOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        final minX = pad.left + _margin;
        final maxX = math.max(minX, w - pad.right - _margin - _size);
        final minY = pad.top + _margin;
        final maxY = math.max(minY, h - pad.bottom - _margin - _size);
        _bounds = Rect.fromLTRB(minX, minY, maxX, maxY);
        final rest = Offset(_left ? minX : maxX, minY + _yFraction * (maxY - minY));
        final pos = _drag ?? rest;
        _current = pos;
        return Stack(
          children: [
            AnimatedPositioned(
              duration: _drag == null ? const Duration(milliseconds: 180) : Duration.zero,
              curve: Curves.easeOutCubic,
              left: pos.dx,
              top: pos.dy,
              width: _size,
              height: _size,
              child: ListenableBuilder(
                listenable: Listenable.merge([runtime.store, runtime.changes]),
                builder: (context, _) => ValueListenableBuilder<LogSpyConnection>(
                  valueListenable: runtime.socket.state,
                  builder: (context, state, _) {
                    final errors = runtime.store.errors.length;
                    final (statusColor, statusWord) = switch (state) {
                      LogSpyConnection.online => (t.success, 'online'),
                      LogSpyConnection.connecting => (t.warning, 'connecting'),
                      LogSpyConnection.offline => (t.destructive, 'offline'),
                      LogSpyConnection.off => (t.mutedForeground, 'off'),
                    };
                    final recording = runtime.recorder.startedAt != null;
                    final tracking = runtime.tracking.value;
                    return Semantics(
                      button: true,
                      label: [
                        'LOGSPY, $statusWord, $errors errors',
                        if (recording) 'recording',
                        if (!tracking) 'tracking off',
                      ].join(', '),
                      excludeSemantics: true,
                      child: GestureDetector(
                        key: const ValueKey('logspy-button'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => ui.openSheet(LogSpySheet.connection),
                        onPanStart: (_) => setState(() => _drag = _current),
                        onPanUpdate: (d) =>
                            setState(() => _drag = _clamp((_drag ?? _current) + d.delta)),
                        onPanEnd: (_) => _end(),
                        onPanCancel: _end,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned.fill(
                              child: Material(
                                color: tracking ? t.accent : t.muted,
                                elevation: tracking ? 6 : 2,
                                shape: CircleBorder(
                                  side: recording
                                      ? BorderSide(color: t.destructive, width: 4)
                                      : BorderSide.none,
                                ),
                                child: Center(
                                  child: Text(
                                    'LS',
                                    style: TextStyle(
                                      color: tracking ? t.accentForeground : t.mutedForeground,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              left: 2,
                              bottom: 2,
                              child: Container(
                                key: const ValueKey('logspy-status-dot'),
                                width: 13,
                                height: 13,
                                decoration: BoxDecoration(
                                  color: statusColor,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: t.background, width: 2),
                                ),
                              ),
                            ),
                            if (recording)
                              Positioned(
                                left: -2,
                                top: -2,
                                child: Container(
                                  key: const ValueKey('logspy-button-recording'),
                                  width: 16,
                                  height: 16,
                                  decoration: BoxDecoration(
                                    color: t.destructive,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: t.background, width: 2),
                                  ),
                                ),
                              ),
                            if (errors > 0)
                              Positioned(
                                right: -4,
                                top: -4,
                                child: Container(
                                  constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                                  padding: const EdgeInsets.symmetric(horizontal: 5),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: t.destructive,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: t.background, width: 1.5),
                                  ),
                                  child: Text(
                                    errors > 99 ? '99+' : '$errors',
                                    style: TextStyle(
                                      color: t.background,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
