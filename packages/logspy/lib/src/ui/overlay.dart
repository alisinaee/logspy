// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart' show CupertinoLocalizations, DefaultCupertinoLocalizations;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/runtime.dart';
import 'connection_sheet.dart';
import 'floating_button.dart';
import 'settings_sheet.dart';
import 'theme.dart';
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
  late LogSpyUi _ui;
  late LogSpyTheme _theme;
  late ThemeData _themeData;
  late final OverlayEntry _entry;
  bool _viewerWasOpen = false;
  bool _sheetWasOpen = false;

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
    _ui = LogSpyUi(widget.runtime)..addListener(_onUiChanged);
    _viewerWasOpen = false;
    _sheetWasOpen = false;
    widget.runtime.openViewerRequests.addListener(_onOpenRequest);
    _theme = widget.runtime.config.theme ?? LogSpyTheme.dark();
    _themeData = buildLogSpyThemeData(_theme);
  }

  void _detach(LogSpyRuntime runtime) {
    runtime.openViewerRequests.removeListener(_onOpenRequest);
    _ui.dispose();
  }

  void _onOpenRequest() => _ui.openViewer();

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
    _detach(widget.runtime);
    super.dispose();
  }

  bool _has<T>(BuildContext context, Type type) {
    try {
      return Localizations.of<T?>(context, type) != null;
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.maybeOf(context) ?? TextDirection.ltr;
    Widget layer = Overlay(initialEntries: [_entry]);
    layer = LogSpyScope(runtime: widget.runtime, theme: _theme, ui: _ui, child: layer);
    layer = Theme(
      data: _themeData,
      child: Material(type: MaterialType.transparency, child: layer),
    );
    final hasLocalizations = _has<MaterialLocalizations>(context, MaterialLocalizations) &&
        _has<WidgetsLocalizations>(context, WidgetsLocalizations) &&
        _has<CupertinoLocalizations>(context, CupertinoLocalizations);
    if (!hasLocalizations) {
      layer = Localizations(
        locale: Localizations.maybeLocaleOf(context) ?? const Locale('en', 'US'),
        delegates: const [
          DefaultMaterialLocalizations.delegate,
          DefaultWidgetsLocalizations.delegate,
          DefaultCupertinoLocalizations.delegate,
        ],
        child: layer,
      );
    }
    layer = Directionality(textDirection: direction, child: layer);
    if (MediaQuery.maybeOf(context) == null) {
      layer = MediaQuery.fromView(view: View.of(context), child: layer);
    }
    return Directionality(
      textDirection: direction,
      child: Stack(
        textDirection: direction,
        fit: StackFit.expand,
        children: [
          widget.child,
          Positioned.fill(child: layer),
        ],
      ),
    );
  }
}

class _LogSpyLayer extends StatelessWidget {
  const _LogSpyLayer();

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final runtime = context.runtime;
    return ListenableBuilder(
      listenable: ui,
      builder: (context, _) => Stack(
        fit: StackFit.expand,
        children: [
          if (runtime.config.showFloatingButton && !ui.viewerOpen)
            const LogSpyFloatingButton(key: ValueKey('logspy-floating')),
          if (ui.viewerOpen) const LogSpyViewer(key: ValueKey('logspy-viewer')),
          switch (ui.sheet) {
            LogSpySheet.none => const SizedBox.shrink(key: ValueKey('logspy-no-sheet')),
            LogSpySheet.connection => const ConnectionSheet(key: ValueKey('logspy-connection')),
            LogSpySheet.settings => const SettingsSheet(key: ValueKey('logspy-settings')),
            LogSpySheet.upload => const UploadSheet(key: ValueKey('logspy-upload')),
          },
          if (ui.toastText != null) LsToast(ui.toastText!, key: const ValueKey('logspy-toast')),
        ],
      ),
    );
  }
}
