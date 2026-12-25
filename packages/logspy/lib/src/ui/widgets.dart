import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/runtime.dart';
import '../format/text.dart';
import 'customization.dart';
import 'strings.dart';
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
class LogSpyController extends ChangeNotifier {
  /// Creates the controller for [runtime].
  LogSpyController(this.runtime);

  /// The running LOGSPY.
  final LogSpyRuntime runtime;

  /// The open sheet.
  LogSpySheet sheet = LogSpySheet.none;

  // The sheet that the open one was opened from.
  LogSpySheet _from = LogSpySheet.none;

  /// Whether the viewer is open.
  bool viewerOpen = false;

  LogSpyTab? _requestedTab;

  /// The request whose detail page is open.
  String? detailId;

  /// Whether console lines are being selected.
  bool selecting = false;

  /// Ids of the selected lines.
  final Set<String> selected = {};

  /// The message in the toast, if any.
  String? toastText;

  /// Optional button text in the toast.
  String? toastActionLabel;

  /// Optional action callback for the toast button.
  VoidCallback? toastAction;

  /// Whether the UI reads right to left. Set by the host.
  bool rtl = false;

  /// [template] with `{name}` style words replaced. Right to left, each value
  /// is isolated so numbers, paths and names keep their own order.
  String fill(String template, Map<String, Object> values) {
    var text = template;
    values.forEach((key, value) {
      text = text.replaceAll('{$key}', rtl ? '\u2068$value\u2069' : '$value');
    });
    return text;
  }

  Timer? _toastTimer;
  bool _disposed = false;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Opens [value] above everything else.
  void openSheet(LogSpySheet value) {
    _from = sheet;
    sheet = value;
    _changed();
  }

  /// Closes the open sheet.
  void closeSheet() {
    sheet = _from = LogSpySheet.none;
    _changed();
  }

  /// Goes back to the sheet that the open one was opened from. Null when there
  /// is none.
  VoidCallback? get backToSheet => _from == LogSpySheet.none
      ? null
      : () {
          sheet = _from;
          _from = LogSpySheet.none;
          _changed();
        };

  /// Opens the viewer and closes any sheet.
  void openViewer() {
    viewerOpen = true;
    sheet = _from = LogSpySheet.none;
    _changed();
  }

  /// Opens the viewer directly on [tab] and closes any sheet.
  void openViewerAt(LogSpyTab tab) {
    _requestedTab = tab;
    openViewer();
  }

  /// Returns and clears the tab requested by [openViewerAt], if any.
  LogSpyTab? takeRequestedTab() {
    final tab = _requestedTab;
    _requestedTab = null;
    return tab;
  }

  /// Closes the viewer.
  void closeViewer() {
    viewerOpen = false;
    detailId = null;
    stopSelecting();
  }

  /// Selects the line with this [id], or takes it out again. The first one
  /// starts selecting, and without any it ends.
  void toggleSelected(String id) {
    if (!selected.remove(id)) selected.add(id);
    selecting = selected.isNotEmpty;
    _changed();
  }

  /// Ends selecting.
  void stopSelecting() {
    selecting = false;
    selected.clear();
    _changed();
  }

  /// Opens or closes the request detail page.
  void showDetail(String? id) {
    detailId = id;
    _changed();
  }

  /// Shows a short message for a few seconds, optionally with an action button.
  void toast(
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
  }) {
    // An action may report after the overlay is gone.
    if (_disposed) return;
    toastText = message;
    toastActionLabel = onAction == null ? null : actionLabel;
    toastAction = actionLabel == null ? null : onAction;
    _toastTimer?.cancel();
    _toastTimer = Timer(
      duration ?? (toastAction != null ? const Duration(seconds: 6) : const Duration(seconds: 3)),
      dismissToast,
    );
    _changed();
  }

  /// Hides the current toast immediately.
  void dismissToast() {
    if (_disposed) return;
    _toastTimer?.cancel();
    _toastTimer = null;
    if (toastText == null && toastActionLabel == null && toastAction == null) return;
    toastText = null;
    toastActionLabel = null;
    toastAction = null;
    _changed();
  }

  /// Whether the viewer has a step to go back to before it closes.
  bool get viewerHasStep => detailId != null || selecting;

  /// Goes back one step. True when there was one.
  bool handleBack() {
    if (sheet != LogSpySheet.none) {
      (backToSheet ?? closeSheet)();
      return true;
    }
    if (detailId != null) {
      showDetail(null);
      return true;
    }
    if (selecting) {
      stopSelecting();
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
    required this.look,
    this.embedded = false,
    required super.child,
  });

  /// The running LOGSPY.
  final LogSpyRuntime runtime;

  /// Colours.
  final LogSpyTheme theme;

  /// What is open.
  final LogSpyController ui;

  /// The app's settings for the UI.
  final LogSpyUi look;

  /// Whether this is a `LogSpyViewer` inside the app's own page.
  final bool embedded;

  /// The nearest scope. Rebuilds the caller when the look changes.
  static LogSpyScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<LogSpyScope>();
    assert(scope != null, 'LogSpyScope missing');
    return scope!;
  }

  /// The nearest scope without subscribing, for `initState`.
  static LogSpyScope read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<LogSpyScope>()!;

  @override
  bool updateShouldNotify(LogSpyScope oldWidget) =>
      oldWidget.theme != theme ||
      oldWidget.look != look ||
      oldWidget.ui != ui ||
      oldWidget.runtime != runtime;
}

/// Shortcuts to the scope.
extension LogSpyContext on BuildContext {
  /// The runtime.
  LogSpyRuntime get runtime => LogSpyScope.of(this).runtime;

  /// The colours.
  LogSpyTheme get lt => LogSpyScope.of(this).theme;

  /// The controller.
  LogSpyController get ui => LogSpyScope.of(this).ui;

  /// The app's settings for the UI.
  LogSpyUi get look => LogSpyScope.of(this).look;

  /// The texts.
  LogSpyStrings get ls => LogSpyScope.of(this).look.strings;
}

/// [base] scaled to the theme's radius; unchanged when it has none.
double corner(LogSpyTheme t, double base) {
  final radius = t.radius;
  return radius == null ? base : base * math.max(0, radius) / 12;
}

/// Writes to LOGSPY's messages that app-supplied UI code threw, once.
void reportUiError(LogSpyRuntime runtime, String what, Object error) {
  if (!runtime.reportedUiErrors.add(what)) return;
  // Later: this can be called while building.
  scheduleMicrotask(
    () => runtime.safely(
      () => runtime.diagnostics.warn('$what threw: ${plainError(error)}'),
    ),
  );
}

/// Monospace text style for logs.
TextStyle monoStyle(LogSpyTheme t, {double size = 12.5, Color? color, FontWeight? weight}) =>
    TextStyle(
      fontFamily: t.monoFontFamily ?? 'monospace',
      fontFamilyFallback: const ['Menlo', 'Consolas', 'Roboto Mono', 'Courier New'],
      fontSize: size,
      height: 1.35,
      color: color ?? t.foreground,
      fontWeight: weight,
    );

/// The Material theme for LOGSPY's own widgets.
ThemeData buildLogSpyThemeData(LogSpyTheme t) {
  final base = t.brightness == Brightness.dark ? ColorScheme.dark : ColorScheme.light;
  final radius = t.radius;
  final shape = radius == null
      ? null
      : RoundedRectangleBorder(borderRadius: BorderRadius.circular(math.max(0, radius)));
  final scheme = base(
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
  final focusColor = t.foreground.withValues(alpha: 0.22);
  final focusRing = BorderSide(color: t.foreground, width: 2);
  final focusOverlay = WidgetStateProperty.resolveWith<Color?>(
    (s) => s.contains(WidgetState.focused) ? focusColor : null,
  );
  WidgetStateProperty<BorderSide?> focusSide([BorderSide? idle]) =>
      WidgetStateProperty.resolveWith<BorderSide?>(
        (s) => s.contains(WidgetState.focused) ? focusRing : idle,
      );
  return ThemeData(
    useMaterial3: true,
    brightness: t.brightness,
    fontFamily: t.fontFamily,
    colorScheme: scheme,
    scaffoldBackgroundColor: t.background,
    canvasColor: t.card,
    cardColor: t.card,
    dividerColor: t.border,
    focusColor: focusColor,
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
        shape: shape,
        backgroundColor: t.accent,
        foregroundColor: t.accentForeground,
        disabledBackgroundColor: t.muted,
        disabledForegroundColor: t.mutedForeground,
      ).copyWith(side: focusSide(), overlayColor: focusOverlay),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: size,
        shape: shape,
        foregroundColor: t.foreground,
        disabledForegroundColor: t.mutedForeground,
      ).copyWith(
        side: focusSide(BorderSide(color: t.border.withValues(alpha: 0.6))),
        overlayColor: focusOverlay,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: size,
        shape: shape,
        foregroundColor: t.accentText,
        disabledForegroundColor: t.mutedForeground,
      ).copyWith(side: focusSide(), overlayColor: focusOverlay),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: t.foreground,
        disabledForegroundColor: t.mutedForeground,
      ).copyWith(side: focusSide(), overlayColor: focusOverlay),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? t.accentForeground : t.mutedForeground,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? t.accent : t.muted,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.focused) ? t.foreground : t.border.withValues(alpha: 0.5),
      ),
      trackOutlineWidth: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.focused) ? 2 : null,
      ),
      overlayColor: focusOverlay,
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? t.accent : Colors.transparent,
      ),
      checkColor: WidgetStateProperty.all(t.accentForeground),
      side: WidgetStateBorderSide.resolveWith(
        (s) => s.contains(WidgetState.focused)
            ? focusRing
            : BorderSide(color: t.mutedForeground, width: 1.5),
      ),
      overlayColor: focusOverlay,
    ),
  );
}

/// A line under a surface edge.
BorderSide hairline(LogSpyTheme t) => BorderSide(color: t.border.withValues(alpha: 0.35));

/// Copies [text] and tells the user. Never throws.
Future<void> copyText(BuildContext context, String text, String done) async {
  final ui = context.ui;
  final failed = context.ls.copyFailed;
  try {
    await Clipboard.setData(ClipboardData(text: text));
    ui.toast(done);
  } catch (_) {
    ui.toast(failed);
  }
}

/// A bottom sheet on phones, a centred card on wide screens.
class LsSheet extends StatelessWidget {
  /// Creates a sheet.
  const LsSheet({
    super.key,
    required this.title,
    required this.onClose,
    required this.child,
    this.onBack,
    this.leading,
  });

  /// Shown before the heading.
  final Widget? leading;

  /// Goes back to where the sheet was opened from. Null shows no arrow.
  final VoidCallback? onBack;

  /// The heading.
  final String title;

  /// Called by the close button and the backdrop.
  final VoidCallback onClose;

  /// The content, scrolls when tall.
  final Widget child;

  static const double _maxWidth = 560;

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final padding = MediaQuery.paddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        // How far a cutout at the side reaches into the sheet.
        final beside = math.max(0.0, (width - _maxWidth) / 2);
        final cutout = EdgeInsets.only(
          left: math.max(0, padding.left - beside),
          right: math.max(0, padding.right - beside),
        );
        final topGap = keyboard > 0 ? 0.0 : 16.0;
        final top = math.min(padding.top, math.max(0.0, height - keyboard - 49));
        final maxHeight = math.max(0.0, height - top - keyboard - topGap);
        final bottomInset = keyboard > 0 ? 0.0 : padding.bottom;
        return Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: onClose,
              child: ColoredBox(color: scrimColor(t)),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: EdgeInsets.only(top: top, bottom: keyboard),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: _maxWidth, maxHeight: maxHeight),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTap: () {},
                    child: Material(
                      color: t.card,
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.vertical(top: Radius.circular(corner(t, 20))),
                        side: hairline(t),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: cutout.add(
                              EdgeInsetsDirectional.only(start: onBack == null ? 16 : 4, end: 4),
                            ),
                            child: Row(
                              children: [
                                if (onBack != null)
                                  IconButton(
                                    icon: const Icon(Icons.arrow_back),
                                    tooltip: context.ls.back,
                                    onPressed: onBack,
                                  ),
                                if (leading != null) leading!,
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
                                  tooltip: context.ls.close,
                                  onPressed: onClose,
                                ),
                              ],
                            ),
                          ),
                          Divider(height: 1, color: t.border.withValues(alpha: 0.35)),
                          Flexible(
                            child: MediaQuery.removeViewInsets(
                              context: context,
                              removeBottom: true,
                              child: SingleChildScrollView(
                                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                                padding: cutout +
                                    EdgeInsets.fromLTRB(
                                      16,
                                      keyboard > 0 ? 8 : 12,
                                      16,
                                      (keyboard > 0 ? 12 : 16) + bottomInset,
                                    ),
                                // A ListTile would keep clear of the cutout wherever
                                // it is.
                                child: MediaQuery.removePadding(
                                  context: context,
                                  removeLeft: true,
                                  removeRight: true,
                                  child: child,
                                ),
                              ),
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
      },
    );
  }
}

/// A row that scrolls sideways when it needs more room than there is: by touch,
/// with a trackpad, and by dragging it with a mouse too.
class LsScrollRow extends StatelessWidget {
  /// Creates a row.
  const LsScrollRow({super.key, required this.children, this.padding});

  /// What is in the row.
  final List<Widget> children;

  /// Room around [children], inside of what scrolls.
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => ScrollConfiguration(
        behavior: ScrollConfiguration.of(context)
            .copyWith(dragDevices: PointerDeviceKind.values.toSet(), scrollbars: false),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: padding,
          child: Row(children: children),
        ),
      );
}

/// A filter chip with a 48 dp touch target.
class LsChip extends StatefulWidget {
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
  State<LsChip> createState() => _LsChipState();
}

class _LsChipState extends State<LsChip> {
  bool _focused = false;

  Object? _activate(Intent _) {
    widget.onTap();
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final selected = widget.selected;
    final c = widget.color ?? t.accentText;
    return FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowFocusHighlight: (value) => setState(() => _focused = value),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: _activate),
        ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(onInvoke: _activate),
      },
      child: Semantics(
        button: true,
        selected: selected,
        label: widget.label,
        onTap: widget.onTap,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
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
                  borderRadius: BorderRadius.circular(corner(t, 17)),
                  border: Border.all(color: selected ? c : t.border.withValues(alpha: 0.35)),
                ),
                foregroundDecoration: _focused
                    ? BoxDecoration(
                        borderRadius: BorderRadius.circular(corner(t, 17)),
                        border: Border.all(color: t.foreground, width: 2),
                      )
                    : null,
                child: Text(
                  widget.label,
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
      ),
    );
  }
}

// Words in a script a monospace font may not have, such as Persian or Chinese.
bool _translated(String text) =>
    text.codeUnits.any((c) => c >= 0x0590 && !(c >= 0x2000 && c < 0x2600));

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
          borderRadius: BorderRadius.circular(corner(context.lt, 6)),
        ),
        child: Text(
          text,
          textDirection: mono && !_translated(text) ? TextDirection.ltr : null,
          style: (mono && !_translated(text)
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
        borderRadius: BorderRadius.circular(corner(t, 12)),
        border: Border.fromBorderSide(hairline(t)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 6, 0),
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
  const LsKv(this.name, this.value, {super.key, this.valueColor, this.code = true});

  /// Whether the value is data from the app, which stays left to right.
  final bool code;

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
              value.isEmpty ? context.ls.emptyValue : value,
              textDirection: code && value.isNotEmpty ? TextDirection.ltr : null,
              textAlign: Directionality.of(context) == TextDirection.rtl ? TextAlign.right : null,
              style: !code && _translated(value)
                  ? TextStyle(color: valueColor ?? t.foreground, fontSize: 12.5, height: 1.35)
                  : monoStyle(t, size: 12.5, color: valueColor),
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
    this.destructive = false,
  });

  /// Leading icon.
  final IconData icon;

  /// Text.
  final String label;

  /// Tap handler, null disables it.
  final VoidCallback? onPressed;

  /// Whether to use the filled accent style.
  final bool primary;

  /// Whether to highlight the action with the error colour.
  final bool destructive;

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
    if (primary) return FilledButton(onPressed: onPressed, child: child);
    if (destructive) {
      final t = context.lt;
      final idle = BorderSide(color: t.destructive.withValues(alpha: 0.6));
      return OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(foregroundColor: t.destructive).copyWith(
          side: WidgetStateProperty.resolveWith(
            (s) =>
                s.contains(WidgetState.focused) ? BorderSide(color: t.foreground, width: 2) : idle,
          ),
        ),
        child: child,
      );
    }
    return OutlinedButton(onPressed: onPressed, child: child);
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

/// The toast at the bottom of the screen (top on Android, clear of the system
/// clipboard card).
class LsToast extends StatelessWidget {
  /// Creates a toast.
  const LsToast(this.text, {super.key, this.actionLabel, this.onAction});

  /// Message.
  final String text;

  /// Optional action button label.
  final String? actionLabel;

  /// Optional action button callback.
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final mq = MediaQuery.of(context);
    final top = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final hasAction = actionLabel != null && onAction != null;
    final card = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Semantics(
        container: true,
        // With a button, only the message is the live region.
        liveRegion: !hasAction,
        child: Material(
          color: t.popover,
          elevation: 6,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(corner(t, 12)),
            side: hairline(t),
          ),
          child: Padding(
            padding: hasAction
                ? const EdgeInsetsDirectional.fromSTEB(16, 4, 8, 4)
                : const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: hasAction
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Semantics(
                          container: true,
                          liveRegion: true,
                          child: Text(text, style: TextStyle(color: t.foreground, fontSize: 14)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: onAction,
                        child: Text(actionLabel!),
                      ),
                    ],
                  )
                : Text(text, style: TextStyle(color: t.foreground, fontSize: 14)),
          ),
        ),
      ),
    );
    return Align(
      alignment: top ? Alignment.topCenter : Alignment.bottomCenter,
      child: Padding(
        padding: top
            ? EdgeInsets.fromLTRB(16, 16 + mq.padding.top, 16, 16)
            : EdgeInsets.fromLTRB(16, 16, 16, 16 + mq.padding.bottom + mq.viewInsets.bottom),
        child: hasAction ? card : IgnorePointer(child: card),
      ),
    );
  }
}

/// What dims the app behind a sheet or the wide viewer.
Color scrimColor(LogSpyTheme t) => t.brightness == Brightness.dark
    ? t.background.withValues(alpha: 0.72)
    : const Color(0x73000000);

/// Rebuilds [builder] once a second.
class LsEverySecond extends StatefulWidget {
  /// Creates the ticker.
  const LsEverySecond({super.key, required this.builder});

  /// What to rebuild.
  final WidgetBuilder builder;

  @override
  State<LsEverySecond> createState() => _LsEverySecondState();
}

class _LsEverySecondState extends State<LsEverySecond> {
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
  Widget build(BuildContext context) => widget.builder(context);
}

/// The app's logo sized for a header, or null.
Widget? logoBox(Widget? logo) => logo == null
    ? null
    : Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 72, maxHeight: 24),
          child: logo,
        ),
      );

/// A short readable form of an error, without the class prefix.
String plainError(Object error) {
  var text = error.toString();
  for (final prefix in const [
    'Exception: ',
    'Bad state: ',
    'Invalid argument(s): ',
    'Invalid argument: ',
    'TimeoutException: ',
  ]) {
    if (text.startsWith(prefix)) text = text.substring(prefix.length);
  }
  return wellFormed(text.length > 200 ? '${cutText(text, 200)}…' : text);
}
