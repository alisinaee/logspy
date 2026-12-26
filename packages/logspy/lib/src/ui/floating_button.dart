import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../transport/socket.dart';
import 'customization.dart';
import 'theme.dart';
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
  static const double _margin = 8;
  static const double _minTouch = 44;

  // Null until the button has been dragged: the configured alignment applies.
  bool? _savedLeft;
  double? _savedY;
  Offset? _drag;
  bool _pressed = false;

  final GlobalKey _face = GlobalKey();

  // The room the button can move in, and its size when a drag started.
  Rect _area = Rect.zero;
  Size _size = const Size(52, 52);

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
        _savedLeft = json['left'] == true;
        if (y is num) _savedY = y.toDouble().clamp(0.0, 1.0);
      });
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        LogSpyFloatingButton.prefsKey,
        jsonEncode({'left': _savedLeft, 'y': _savedY}),
      );
    } catch (_) {}
  }

  Alignment _first(BuildContext context) {
    try {
      return context.look.button.alignment.resolve(Directionality.of(context));
    } catch (_) {
      return const Alignment(1, 0.4);
    }
  }

  bool _left(BuildContext context) => _savedLeft ?? _first(context).x < 0;

  double _y(BuildContext context) => _savedY ?? ((_first(context).y + 1) / 2).clamp(0.0, 1.0);

  double get _maxX => math.max(_area.left, _area.right - _size.width);
  double get _maxY => math.max(_area.top, _area.bottom - _size.height);

  void _start() {
    _size = _face.currentContext?.size ?? _size;
    setState(() {
      _drag = Offset(
        _left(context) ? _area.left : _maxX,
        _area.top + _y(context) * (_maxY - _area.top),
      );
    });
  }

  void _move(Offset delta) {
    final from = _drag;
    if (from == null) return;
    setState(() {
      _drag = Offset(
        (from.dx + delta.dx).clamp(_area.left, _maxX),
        (from.dy + delta.dy).clamp(_area.top, _maxY),
      );
    });
  }

  void _end() {
    final drag = _drag;
    if (drag == null) return;
    final span = _maxY - _area.top;
    setState(() {
      _savedLeft = drag.dx + _size.width / 2 < _area.center.dx;
      _savedY = span <= 0 ? 0.5 : ((drag.dy - _area.top) / span).clamp(0.0, 1.0);
      _drag = null;
    });
    unawaited(_save());
  }

  Alignment _alignment(BuildContext context) {
    final drag = _drag;
    if (drag == null) return Alignment(_left(context) ? -1 : 1, _y(context) * 2 - 1);
    double part(double value, double from, double to) =>
        to > from ? (value - from) / (to - from) * 2 - 1 : 0;
    return Alignment(part(drag.dx, _area.left, _maxX), part(drag.dy, _area.top, _maxY));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final runtime = context.runtime;
    final ui = context.ui;
    final look = context.look;
    final s = context.ls;
    final pad = MediaQuery.paddingOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final insets = pad + const EdgeInsets.all(_margin);
        _area = insets.deflateRect(Offset.zero & constraints.biggest);
        return Padding(
          padding: insets,
          child: AnimatedAlign(
            duration: _drag == null ? const Duration(milliseconds: 180) : Duration.zero,
            curve: Curves.easeOutCubic,
            alignment: _alignment(context),
            child: ListenableBuilder(
              listenable: Listenable.merge([runtime.store, runtime.changes]),
              builder: (context, _) => ValueListenableBuilder<LogSpyConnection>(
                valueListenable: runtime.socket.state,
                builder: (context, state, _) {
                  final since = runtime.recorder.startedAt;
                  final button = LogSpyButtonState(
                    connection: state,
                    errorCount: runtime.store.errors.length,
                    newErrorCount: runtime.store.unseenErrorCount,
                    isTracking: runtime.tracking.value,
                    isRecording: since != null,
                    recordingSince: since,
                  );
                  final word = switch (state) {
                    LogSpyConnection.online => s.buttonOnline,
                    LogSpyConnection.connecting => s.buttonConnecting,
                    LogSpyConnection.offline => s.buttonOffline,
                    LogSpyConnection.off =>
                      runtime.endpoints.hasServer ? s.buttonOff : s.buttonOnDevice,
                  };
                  final opacity = look.button.idleOpacity;
                  Widget face = _faceFor(context, t, button);
                  if (opacity < 1) {
                    face = Opacity(
                      opacity: _pressed || _drag != null ? 1 : opacity.clamp(0.0, 1.0),
                      child: face,
                    );
                  }
                  return Semantics(
                    container: true,
                    button: true,
                    label: [
                      ui.fill(s.buttonLabel, {
                        'title': look.title ?? 'LOGSPY',
                        'status': word,
                        'count': button.newErrorCount,
                      }),
                      if (button.isRecording) s.buttonRecording,
                      if (!button.isTracking) s.buttonTrackingOff,
                    ].join(', '),
                    onTap: () => ui.openSheet(LogSpySheet.connection),
                    excludeSemantics: true,
                    child: GestureDetector(
                      key: const ValueKey('logspy-button'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => ui.openSheet(LogSpySheet.connection),
                      onTapDown: (_) => setState(() => _pressed = true),
                      onTapUp: (_) => setState(() => _pressed = false),
                      onTapCancel: () => setState(() => _pressed = false),
                      onPanStart: (_) => _start(),
                      onPanUpdate: (d) => _move(d.delta),
                      onPanEnd: (_) => _end(),
                      onPanCancel: _end,
                      child: ConstrainedBox(
                        key: _face,
                        constraints:
                            const BoxConstraints(minWidth: _minTouch, minHeight: _minTouch),
                        child: Center(widthFactor: 1, heightFactor: 1, child: face),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _faceFor(BuildContext context, LogSpyTheme t, LogSpyButtonState state) {
    final runtime = context.runtime;
    final builder = context.look.button.builder;
    if (builder == null) return _standard(context, t, state);
    Widget custom(BuildContext context) {
      try {
        return builder(context, state);
      } catch (error) {
        reportUiError(runtime, 'The button builder', error);
        return _standard(context, t, state);
      }
    }

    // Bounded, so a builder that fills its parent cannot cover the app.
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 280, maxHeight: 120),
      child: state.isRecording ? LsEverySecond(builder: custom) : Builder(builder: custom),
    );
  }

  Widget _standard(BuildContext context, LogSpyTheme t, LogSpyButtonState state) {
    final style = context.look.button;
    final errors = state.newErrorCount;
    final tracking = state.isTracking;
    final recording = state.isRecording;
    final statusColor = switch (state.connection) {
      LogSpyConnection.online => t.success,
      LogSpyConnection.connecting => t.warning,
      LogSpyConnection.offline => t.destructive,
      LogSpyConnection.off => t.mutedForeground,
    };
    final ink = tracking ? t.accentForeground : t.mutedForeground;
    return SizedBox.square(
      dimension: math.max(0, style.size),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Material(
              color: tracking ? t.accent : t.muted,
              elevation: tracking ? 6 : 2,
              shape: CircleBorder(
                side: recording ? BorderSide(color: t.destructive, width: 4) : BorderSide.none,
              ),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: style.icon != null
                        ? IconTheme.merge(
                            data: IconThemeData(color: ink),
                            child: style.icon!,
                          )
                        : Text(
                            style.label,
                            style: TextStyle(
                              color: ink,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                            ),
                          ),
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
    );
  }
}
