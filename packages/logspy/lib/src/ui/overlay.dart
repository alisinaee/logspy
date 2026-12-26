import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../core/runtime.dart';
import 'connection_sheet.dart';
import 'floating_button.dart';
import 'issue_report_sheet.dart';
import 'mask.dart';
import 'surroundings.dart';
import 'settings_sheet.dart';
import 'upload_sheet.dart';
import 'viewer.dart';
import 'widgets.dart';

/// Floating button and on-device viewer.
///
/// Sits above the app's Navigator, so it hosts its own [Overlay], sheets and
/// toast and never uses `Navigator` or `showDialog`.
class LogSpyOverlay extends StatefulWidget {
  /// Creates the overlay.
  const LogSpyOverlay({super.key, required this.runtime, required this.child});

  /// The running LOGSPY.
  final LogSpyRuntime runtime;

  /// The app.
  final Widget child;

  @override
  State<LogSpyOverlay> createState() => _LogSpyOverlayState();
}

class _LogSpyOverlayState extends State<LogSpyOverlay> with WidgetsBindingObserver {
  static const Duration _holdTime = Duration(milliseconds: 600);

  late LogSpyController _ui;
  LogSpyThemeCache _theme = LogSpyThemeCache();
  final GlobalKey _boundaryKey = GlobalKey();
  late final OverlayEntry _entry;
  bool _viewerWasOpen = false;
  bool _sheetWasOpen = false;

  // The extra ways in are only listened for while they are set.
  bool _onKeys = false;
  bool _onTouches = false;
  final Map<int, Offset> _fingers = {};
  Timer? _hold;

  @override
  void initState() {
    super.initState();
    _entry = OverlayEntry(builder: (context) => const _LogSpyLayer());
    _attach();
    _observeBeforeApp();
  }

  // Observers are asked about a system back in the order they were added, and
  // the WidgetsApp above was added first, so it would pop the app's page
  // behind an open viewer. Add this one ahead of it. didPopRoute returns false
  // when nothing is open, so the app is otherwise unaffected.
  void _observeBeforeApp() {
    final binding = WidgetsBinding.instance;
    WidgetsBindingObserver? app;
    try {
      final Object? state = context.findAncestorStateOfType<State<WidgetsApp>>();
      if (state is WidgetsBindingObserver && binding.removeObserver(state)) app = state;
    } catch (_) {}
    binding.addObserver(this);
    if (app != null) binding.addObserver(app);
  }

  // An app on its root route does not receive an Android predictive back
  // unless the framework is told that it has something to close.
  void _onUiChanged() {
    final viewer = _ui.viewerOpen;
    final sheet = _ui.sheet != LogSpySheet.none;
    final opened = (viewer && !_viewerWasOpen) || (sheet && !_sheetWasOpen);
    _viewerWasOpen = viewer;
    _sheetWasOpen = sheet;
    if (!opened || !mounted) return;
    try {
      const NavigationNotification(canHandlePop: true).dispatch(context);
    } catch (_) {}
  }

  void _attach() {
    _ui = LogSpyController(widget.runtime)..addListener(_onUiChanged);
    _viewerWasOpen = false;
    _sheetWasOpen = false;
    _theme = LogSpyThemeCache();
    widget.runtime.openViewerRequests.addListener(_onOpenRequest);
    widget.runtime.openIssueReporterRequests.addListener(_onOpenIssueReporter);
    widget.runtime.lookChanges.addListener(_onLook);
    widget.runtime.screenshotCapture = _captureScreenshot;
    _listenForShortcuts();
  }

  void _detach(LogSpyRuntime runtime) {
    if (identical(runtime.screenshotCapture, _captureScreenshot)) {
      runtime.screenshotCapture = null;
    }
    runtime.openViewerRequests.removeListener(_onOpenRequest);
    runtime.openIssueReporterRequests.removeListener(_onOpenIssueReporter);
    runtime.lookChanges.removeListener(_onLook);
    _ui.dispose();
  }

  Future<String?> _captureScreenshot() async {
    if (!mounted || !widget.runtime.config.allowScreenshot || widget.runtime.paused) {
      return null;
    }
    LogSpyMask.capturing.value = true;
    try {
      await WidgetsBinding.instance.endOfFrame;
      final object = _boundaryKey.currentContext?.findRenderObject();
      if (object is! RenderRepaintBoundary) return null;
      final size = object.size;
      if (size.isEmpty) return null;
      final longest = math.max(size.width, size.height);
      final ratio = longest > 720 ? 720 / longest : 1.0;
      final image = await object.toImage(pixelRatio: ratio);
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) return null;
        return 'data:image/png;base64,${base64Encode(data.buffer.asUint8List())}';
      } finally {
        image.dispose();
      }
    } catch (_) {
      return null;
    } finally {
      LogSpyMask.capturing.value = false;
    }
  }

  void _onOpenRequest() => _ui.openViewer();

  void _onOpenIssueReporter() => _ui.openSheet(LogSpySheet.reportIssue);

  void _onLook() {
    _listenForShortcuts();
    setState(() {});
  }

  void _listenForShortcuts({bool stop = false}) {
    final keys = !stop && widget.runtime.look.openShortcut != null;
    if (keys != _onKeys) {
      _onKeys = keys;
      if (keys) {
        HardwareKeyboard.instance.addHandler(_onKey);
      } else {
        HardwareKeyboard.instance.removeHandler(_onKey);
      }
    }
    final touches = !stop && widget.runtime.look.openWithTwoFingerHold;
    if (touches != _onTouches) {
      _onTouches = touches;
      // A global route only watches: it takes no part in the app's gestures.
      final router = GestureBinding.instance.pointerRouter;
      if (touches) {
        router.addGlobalRoute(_onPointer);
      } else {
        router.removeGlobalRoute(_onPointer);
        _hold?.cancel();
        _fingers.clear();
      }
    }
  }

  bool _onKey(KeyEvent event) {
    final shortcut = widget.runtime.look.openShortcut;
    if (shortcut == null) return false;
    try {
      if (!shortcut.accepts(event, HardwareKeyboard.instance)) return false;
    } catch (error) {
      reportUiError(widget.runtime, 'The open shortcut', error);
      return false;
    }
    _ui.openViewer();
    return true;
  }

  void _onPointer(PointerEvent event) {
    if (event.kind != PointerDeviceKind.touch) return;
    if (event is PointerDownEvent) {
      _fingers[event.pointer] = event.position;
      _hold?.cancel();
      if (_fingers.length == 2 && !_ui.viewerOpen) _hold = Timer(_holdTime, _onHeld);
    } else if (event is PointerMoveEvent) {
      final from = _fingers[event.pointer];
      if (from != null && (event.position - from).distance > kTouchSlop) _hold?.cancel();
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _fingers.remove(event.pointer);
      _hold?.cancel();
    }
  }

  void _onHeld() {
    if (!mounted) return;
    final held = _fingers.keys.toList();
    _ui.openViewer();
    // So lifting the fingers is not also a tap in the app.
    held.forEach(GestureBinding.instance.cancelPointer);
  }

  @override
  void didUpdateWidget(LogSpyOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.runtime != widget.runtime) {
      _detach(oldWidget.runtime);
      _attach();
    }
  }

  @override
  Future<bool> didPopRoute() async => _ui.handleBack();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _listenForShortcuts(stop: true);
    _detach(widget.runtime);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.maybeOf(context) ?? TextDirection.ltr;
    final layer = buildLogSpyHost(context, controller: _ui, cache: _theme, entry: _entry);
    return Directionality(
      textDirection: direction,
      child: Stack(
        textDirection: direction,
        fit: StackFit.expand,
        children: [
          RepaintBoundary(key: _boundaryKey, child: widget.child),
          Positioned.fill(child: layer),
        ],
      ),
    );
  }
}

class _LogSpyLayer extends StatelessWidget {
  const _LogSpyLayer();

  // How light the icons in the status bar have to be. Null leaves them: under a
  // light sheet the app is dimmed, but still there.
  Brightness? _icons(BuildContext context) {
    if (context.lt.brightness == Brightness.dark) return Brightness.light;
    final fills = context.ui.viewerOpen && !LogSpyViewerPanel.isPanelOn(MediaQuery.sizeOf(context));
    return fills ? Brightness.dark : null;
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final runtime = context.runtime;
    return ListenableBuilder(
      listenable: ui,
      builder: (context, _) {
        final covered = ui.viewerOpen || ui.sheet != LogSpySheet.none;
        final toast = ui.toastText == null
            ? null
            : LsToast(
                ui.toastText!,
                key: const ValueKey('logspy-toast'),
                actionLabel: ui.toastActionLabel,
                onAction: ui.toastAction,
              );
        // A button in it has to be where Tab goes.
        final toastInFront = covered && ui.toastAction != null;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (runtime.showFloatingButton && !ui.viewerOpen)
              const LogSpyFloatingButton(key: ValueKey('logspy-floating')),
            if (covered)
              _Front(
                key: const ValueKey('logspy-front'),
                icons: _icons(context),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (ui.viewerOpen) const LogSpyViewerPanel(key: ValueKey('logspy-viewer')),
                    switch (ui.sheet) {
                      LogSpySheet.none => const SizedBox.shrink(key: ValueKey('logspy-no-sheet')),
                      LogSpySheet.connection =>
                        const ConnectionSheet(key: ValueKey('logspy-connection')),
                      LogSpySheet.settings => const SettingsSheet(key: ValueKey('logspy-settings')),
                      LogSpySheet.upload => const UploadSheet(key: ValueKey('logspy-upload')),
                      LogSpySheet.reportIssue =>
                        const IssueReportSheet(key: ValueKey('logspy-report-issue')),
                    },
                    if (toastInFront) toast!,
                  ],
                ),
              ),
            if (toast != null && !toastInFront) toast,
          ],
        );
      },
    );
  }
}

/// What covers the app, and has the keyboard and the status bar as long as it
/// does.
class _Front extends StatefulWidget {
  const _Front({super.key, required this.icons, required this.child});

  /// For the icons in the status bar. Null leaves them as they are.
  final Brightness? icons;

  final Widget child;

  @override
  State<_Front> createState() => _FrontState();
}

class _FrontState extends State<_Front> {
  static bool get _hasStatusBar =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  final FocusScopeNode _scope = FocusScopeNode(debugLabel: 'LOGSPY');

  // How the app had the status bar, if it ever said so.
  // ignore: invalid_use_of_visible_for_testing_member
  final SystemUiOverlayStyle? _before = SystemChrome.latestStyle;
  bool _changedIcons = false;

  @override
  void initState() {
    super.initState();
    // When the scope is gone, Flutter gives the focus back to the app.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scope.requestFocus();
    });
  }

  // Now, not in dispose: in this frame the page of the app is asked for its
  // style, and that one counts.
  @override
  void deactivate() {
    if (_changedIcons) {
      SystemChrome.setSystemUIOverlayStyle(
        (_before ?? const SystemUiOverlayStyle()).copyWith(
          // Else what Android and iOS start with.
          statusBarIconBrightness: _before?.statusBarIconBrightness ?? Brightness.light,
          statusBarBrightness: _before?.statusBarBrightness ??
              WidgetsBinding.instance.platformDispatcher.platformBrightness,
        ),
      );
    }
    super.deactivate();
  }

  @override
  void dispose() {
    _scope.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final icons = _hasStatusBar ? widget.icons : null;
    if (icons != null) _changedIcons = true;
    // To a screen reader the app is as covered as it is to the eye.
    return BlockSemantics(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (icons != null)
            AnnotatedRegion<SystemUiOverlayStyle>(
              key: const ValueKey('logspy-status-bar'),
              value: SystemUiOverlayStyle(
                statusBarIconBrightness: icons,
                statusBarBrightness: icons == Brightness.dark ? Brightness.light : Brightness.dark,
              ),
              child: const SizedBox.expand(),
            ),
          FocusScope(key: const ValueKey('logspy-focus'), node: _scope, child: widget.child),
        ],
      ),
    );
  }
}
