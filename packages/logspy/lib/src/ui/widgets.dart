import 'dart:async';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/runtime.dart';
import 'theme.dart';

/// Which sheet is open above the app.
enum LogSpySheet {
  /// None.
  none,

  /// Connection details and shortcuts.
  connection,

  /// Keep-logs, levels and request kinds.
  settings,

  /// Upload the recording.
  upload,
}

/// What the on-device UI is showing right now. Hosted by the overlay.
class LogSpyUi extends ChangeNotifier {
  /// Creates the controller for [runtime].
  LogSpyUi(this.runtime);

  /// The running LOGSPY.
  final LogSpyRuntime runtime;

  /// The open sheet.
  LogSpySheet sheet = LogSpySheet.none;

  /// Whether the viewer is open.
  bool viewerOpen = false;

  /// The request whose detail page is open.
  String? detailId;

  /// The message in the toast, if any.
  String? toastText;

  Timer? _toastTimer;
  bool _disposed = false;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Opens [value] above everything else.
  void openSheet(LogSpySheet value) {
    sheet = value;
    _changed();
  }

  /// Closes the open sheet.
  void closeSheet() {
    sheet = LogSpySheet.none;
    _changed();
  }

  /// Opens the viewer and closes any sheet.
  void openViewer() {
    viewerOpen = true;
    sheet = LogSpySheet.none;
    _changed();
  }

  /// Closes the viewer.
  void closeViewer() {
    viewerOpen = false;
    detailId = null;
    _changed();
  }

  /// Opens or closes the request detail page.
  void showDetail(String? id) {
    detailId = id;
    _changed();
  }

  /// Shows a short message for a few seconds.
  void toast(String message) {
    // An action may report after the overlay is gone.
    if (_disposed) return;
    toastText = message;
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(seconds: 3), () {
      toastText = null;
      _changed();
    });
    _changed();
  }

  /// Closes the top-most layer. True when something was closed.
  bool handleBack() {
    if (sheet != LogSpySheet.none) {
      closeSheet();
      return true;
    }
    if (detailId != null) {
      showDetail(null);
      return true;
    }
    if (viewerOpen) {
      closeViewer();
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    _disposed = true;
    _toastTimer?.cancel();
    super.dispose();
  }
}

/// Gives the on-device UI its runtime, colours and controller.
class LogSpyScope extends InheritedWidget {
  /// Creates the scope.
  const LogSpyScope({
    super.key,
    required this.runtime,
    required this.theme,
    required this.ui,
    required super.child,
  });

  /// The running LOGSPY.
  final LogSpyRuntime runtime;

  /// Colours.
  final LogSpyTheme theme;

  /// What is open.
  final LogSpyUi ui;

  /// The nearest scope. Does not subscribe, the scope never changes.
  static LogSpyScope of(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<LogSpyScope>();
    assert(scope != null, 'LogSpyScope missing');
    return scope!;
  }

  @override
  bool updateShouldNotify(LogSpyScope oldWidget) =>
      oldWidget.theme != theme || oldWidget.runtime != runtime;
}

/// Shortcuts to the scope.
extension LogSpyContext on BuildContext {
  /// The runtime.
  LogSpyRuntime get runtime => LogSpyScope.of(this).runtime;

  /// The colours.
  LogSpyTheme get lt => LogSpyScope.of(this).theme;

  /// The controller.
  LogSpyUi get ui => LogSpyScope.of(this).ui;
}

/// Monospace text style for logs.
TextStyle monoStyle(LogSpyTheme t, {double size = 12.5, Color? color, FontWeight? weight}) =>
    TextStyle(
      fontFamily: 'monospace',
      fontFamilyFallback: const ['Menlo', 'Consolas', 'Roboto Mono', 'Courier New'],
      fontSize: size,
      height: 1.35,
      color: color ?? t.foreground,
      fontWeight: weight,
    );

/// The Material theme for LOGSPY's own widgets.
ThemeData buildLogSpyThemeData(LogSpyTheme t) {
  final scheme = ColorScheme.dark(
    primary: t.accent,
    onPrimary: t.accentForeground,
    secondary: t.accent,
    onSecondary: t.accentForeground,
    surface: t.card,
    onSurface: t.foreground,
    error: t.destructive,
    onError: t.background,
    outline: t.border,
    outlineVariant: t.border,
    surfaceContainerHighest: t.muted,
    onSurfaceVariant: t.mutedForeground,
  );
  const size = Size(64, 48);
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: t.background,
    canvasColor: t.card,
    cardColor: t.card,
    dividerColor: t.border,
    splashFactory: InkRipple.splashFactory,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: t.accentText,
      selectionColor: t.accent.withValues(alpha: 0.4),
      selectionHandleColor: t.accentText,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: size,
        backgroundColor: t.accent,
        foregroundColor: t.accentForeground,
        disabledBackgroundColor: t.muted,
        disabledForegroundColor: t.mutedForeground,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: size,
        foregroundColor: t.foreground,
        disabledForegroundColor: t.mutedForeground,
        side: BorderSide(color: t.border.withValues(alpha: 0.6)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: size,
        foregroundColor: t.accentText,
        disabledForegroundColor: t.mutedForeground,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: t.foreground,
        disabledForegroundColor: t.mutedForeground,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? t.accentForeground : t.mutedForeground,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? t.accent : t.muted,
      ),
      trackOutlineColor: WidgetStateProperty.all(t.border.withValues(alpha: 0.5)),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? t.accent : Colors.transparent,
      ),
      checkColor: WidgetStateProperty.all(t.accentForeground),
      side: BorderSide(color: t.mutedForeground, width: 1.5),
    ),
  );
}

/// A line under a surface edge.
BorderSide hairline(LogSpyTheme t) => BorderSide(color: t.border.withValues(alpha: 0.35));

/// Copies [text] and tells the user. Never throws.
Future<void> copyText(BuildContext context, String text, String done) async {
  final ui = context.ui;
  try {
    await Clipboard.setData(ClipboardData(text: text));
    ui.toast(done);
  } catch (_) {
    ui.toast('Could not copy. Try again.');
  }
}

/// A bottom sheet on phones, a centred card on wide screens.
class LsSheet extends StatelessWidget {
  /// Creates a sheet.
  const LsSheet({super.key, required this.title, required this.onClose, required this.child});

  /// The heading.
  final String title;

  /// Called by the close button and the backdrop.
  final VoidCallback onClose;

  /// The content, scrolls when tall.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final mq = MediaQuery.of(context);
    final keyboard = mq.viewInsets.bottom;
    final maxHeight = math.max(200.0, mq.size.height - mq.padding.top - keyboard - 16);
    final bottomInset = keyboard > 0 ? 0.0 : mq.padding.bottom;
    return Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onClose,
          child: ColoredBox(color: t.background.withValues(alpha: 0.72)),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.only(bottom: keyboard),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 560, maxHeight: maxHeight),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                child: Material(
                  color: t.card,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                    side: hairline(t),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(left: 16, right: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Semantics(
                                header: true,
                                child: Text(
                                  title,
                                  style: TextStyle(
                                    color: t.foreground,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close),
                              tooltip: 'Close',
                              onPressed: onClose,
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: t.border.withValues(alpha: 0.35)),
                      Flexible(
                        child: SingleChildScrollView(
                          padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottomInset),
                          child: child,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A filter chip with a 48 dp touch target.
class LsChip extends StatelessWidget {
  /// Creates a chip.
  const LsChip(
      {super.key, required this.label, required this.selected, required this.onTap, this.color});

  /// Text.
  final String label;

  /// Whether the filter is on.
  final bool selected;

  /// Tap handler.
  final VoidCallback onTap;

  /// Colour of the dot and the border when selected. Defaults to the accent.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final c = color ?? t.accentText;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Center(
            widthFactor: 1,
            child: Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? c.withValues(alpha: 0.18) : t.muted,
                borderRadius: BorderRadius.circular(17),
                border: Border.all(color: selected ? c : t.border.withValues(alpha: 0.35)),
              ),
              child: Text(
                label,
                style: TextStyle(
                  color: selected ? c : t.mutedForeground,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small read-only pill, for status codes and tags.
class LsPill extends StatelessWidget {
  /// Creates a pill.
  const LsPill(this.text, {super.key, required this.color, this.mono = false});

  /// Text.
  final String text;

  /// Text and tint colour.
  final Color color;

  /// Use the monospace font.
  final bool mono;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          text,
          style: (mono
                  ? monoStyle(context.lt, size: 11.5, color: color)
                  : TextStyle(color: color, fontSize: 11.5))
              .copyWith(fontWeight: FontWeight.w600),
        ),
      );
}

/// Centred plain-words message for an empty list.
class LsEmpty extends StatelessWidget {
  /// Creates an empty state.
  const LsEmpty(this.text, {super.key});

  /// What to tell the user.
  final String text;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: context.lt.mutedForeground, fontSize: 14, height: 1.4),
          ),
        ),
      );
}

/// A titled card.
class LsCard extends StatelessWidget {
  /// Creates a card.
  const LsCard({super.key, required this.title, required this.child, this.trailing});

  /// Heading.
  final String title;

  /// Body.
  final Widget child;

  /// Widget at the right end of the heading.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      decoration: BoxDecoration(
        color: t.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.fromBorderSide(hairline(t)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 6, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      color: t.accentText,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(14, 6, 14, 12), child: child),
        ],
      ),
    );
  }
}

/// A name and a selectable value.
class LsKv extends StatelessWidget {
  /// Creates a row.
  const LsKv(this.name, this.value, {super.key, this.valueColor});

  /// Left text.
  final String name;

  /// Right text.
  final String value;

  /// Colour of the value.
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child:
                Text(name, style: TextStyle(color: t.mutedForeground, fontSize: 12.5, height: 1.4)),
          ),
          Expanded(
            child: SelectableText(
              value.isEmpty ? '(empty)' : value,
              style: monoStyle(t, size: 12.5, color: valueColor),
            ),
          ),
        ],
      ),
    );
  }
}

/// A full-width labelled button used in sheets.
class LsAction extends StatelessWidget {
  /// Creates an action.
  const LsAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.primary = false,
  });

  /// Leading icon.
  final IconData icon;

  /// Text.
  final String label;

  /// Tap handler, null disables it.
  final VoidCallback? onPressed;

  /// Whether to use the filled accent style.
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 8),
        Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
      ],
    );
    return primary
        ? FilledButton(onPressed: onPressed, child: child)
        : OutlinedButton(onPressed: onPressed, child: child);
  }
}

/// The running time since [since] as mm:ss, updated every second.
class LsElapsed extends StatefulWidget {
  /// Creates the clock.
  const LsElapsed(this.since, {super.key, this.style});

  /// When the count started.
  final DateTime since;

  /// Text style.
  final TextStyle? style;

  @override
  State<LsElapsed> createState() => _LsElapsedState();
}

class _LsElapsedState extends State<LsElapsed> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final seconds = math.max(0, DateTime.now().difference(widget.since).inSeconds);
    final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
    return Text('$minutes:${(seconds % 60).toString().padLeft(2, '0')}', style: widget.style);
  }
}

/// The toast at the bottom of the screen.
class LsToast extends StatelessWidget {
  /// Creates a toast.
  const LsToast(this.text, {super.key});

  /// Message.
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final mq = MediaQuery.of(context);
    return Align(
      alignment: Alignment.bottomCenter,
      child: IgnorePointer(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + mq.padding.bottom + mq.viewInsets.bottom),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Semantics(
              liveRegion: true,
              child: Material(
                color: t.popover,
                elevation: 6,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: hairline(t),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Text(text, style: TextStyle(color: t.foreground, fontSize: 14)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A short readable form of an error, without the class prefix.
String plainError(Object error) {
  var text = error.toString();
  for (final prefix in const [
    'Exception: ',
    'Bad state: ',
    'Invalid argument(s): ',
    'Invalid argument: '
  ]) {
    if (text.startsWith(prefix)) text = text.substring(prefix.length);
  }
  return text.length > 200 ? '${text.substring(0, 200)}…' : text;
}
