// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/runtime.dart';
import 'surroundings.dart';
import 'strings.dart';
import 'viewer.dart';
import 'widgets.dart';

/// The log viewer as a widget of your own, for example on your app's debug
/// screen. Works with or without `LogSpy.overlay`.
///
/// ```dart
/// Scaffold(
///   appBar: AppBar(title: const Text('Debug')),
///   body: const LogSpyViewer(),
/// );
/// ```
///
/// It fills the space it is given, and follows `LogSpyConfig.ui` and
/// `LogSpy.setUi`. It has no close button: your screen has its own way back.
/// While LOGSPY is off it only says so. [LogSpy.run] or [LogSpy.init] must have
/// run before it is built.
class LogSpyViewer extends StatefulWidget {
  /// Creates the viewer.
  const LogSpyViewer({super.key});

  @override
  State<LogSpyViewer> createState() => _LogSpyViewerState();
}

class _LogSpyViewerState extends State<LogSpyViewer> {
  // Read once: LOGSPY does not start or stop under a running viewer.
  final LogSpyRuntime? _runtime = LogSpyRuntime.instance;
  LogSpyController? _ui;
  OverlayEntry? _entry;
  final LogSpyThemeCache _theme = LogSpyThemeCache();

  @override
  void initState() {
    super.initState();
    final runtime = _runtime;
    if (runtime == null) return;
    runtime.onBindingReady();
    _ui = LogSpyController(runtime);
    _entry = OverlayEntry(builder: (context) => const _EmbeddedLayer());
    runtime.lookChanges.addListener(_onLook);
  }

  void _onLook() => setState(() {});

  @override
  void dispose() {
    _runtime?.lookChanges.removeListener(_onLook);
    _ui?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ui = _ui;
    if (ui == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            const LogSpyStrings().viewerOff,
            textAlign: TextAlign.center,
            textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
          ),
        ),
      );
    }
    final host = buildLogSpyHost(
      context,
      controller: ui,
      cache: _theme,
      entry: _entry!,
      embedded: true,
    );
    // Back closes the request page, or ends selecting, before it leaves the
    // app's screen.
    return ListenableBuilder(
      listenable: ui,
      child: LayoutBuilder(
        builder: (context, constraints) => SizedBox(
          width: constraints.hasBoundedWidth ? null : 400,
          height: constraints.hasBoundedHeight ? null : 560,
          child: host,
        ),
      ),
      builder: (context, child) => PopScope<Object?>(
        canPop: !ui.viewerHasStep,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) ui.handleBack();
        },
        child: child!,
      ),
    );
  }
}

class _EmbeddedLayer extends StatelessWidget {
  const _EmbeddedLayer();

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return ListenableBuilder(
      listenable: ui,
      builder: (context, _) => Stack(
        fit: StackFit.expand,
        children: [
          const LogSpyViewerPanel(key: ValueKey('logspy-embedded-viewer')),
          if (ui.toastText != null)
            LsToast(ui.toastText!, actionLabel: ui.toastActionLabel, onAction: ui.toastAction),
        ],
      ),
    );
  }
}
