import 'dart:async';

import 'package:flutter/widgets.dart';

import '../transport/socket.dart';
import 'strings.dart';
import 'theme.dart';

/// How LOGSPY's on-device UI looks and behaves.
///
/// Pass it as `LogSpyConfig(ui: ...)`, or change it while the app runs with
/// `LogSpy.setUi`. Everything has a default; an empty `LogSpyUi()` is the
/// standard LOGSPY.
///
/// ```dart
/// LogSpyConfig.fromEnvironment(
///   ui: const LogSpyUi(title: 'Acme QA', followAppTheme: true),
/// );
/// ```
@immutable
class LogSpyUi {
  /// Creates the settings.
  const LogSpyUi({
    this.theme,
    this.followAppTheme = false,
    this.title,
    this.logo,
    this.showButton = true,
    this.button = const LogSpyButton(),
    this.tabs,
    this.menuItems = const [],
    this.hiddenMenuItems = const {},
    this.strings = const LogSpyStrings(),
    this.openShortcut,
    this.openWithTwoFingerHold = false,
    this.openOnShake = false,
    this.reportIssueOnShake = false,
    this.onShake,
  });

  /// Colours, corners and fonts. Wins over `LogSpyConfig.theme`.
  final LogSpyTheme? theme;

  /// Take the colours from the app's own `ColorScheme`, light or dark, and
  /// follow its changes. Corners and fonts still come from [theme]. The theme
  /// is read where `LogSpy.overlay` or [LogSpyViewer] sits, so it needs a
  /// `MaterialApp` (or a `Theme` above that place).
  final bool followAppTheme;

  /// Name at the top of the sheet and the viewer. Null shows `LOGSPY`.
  final String? title;

  /// Shown before the title, at most 24 logical pixels high.
  final Widget? logo;

  /// Show the floating button. It is hidden when this or
  /// `LogSpyConfig.showFloatingButton` is false.
  final bool showButton;

  /// How the floating button looks.
  final LogSpyButton button;

  /// Which tabs the viewer has, in order. Null, or an empty list, shows the
  /// built-in ones.
  final List<LogSpyTab>? tabs;

  /// Your own items at the end of the sheet.
  final List<LogSpyMenuItem> menuItems;

  /// Built-in parts of the sheet to leave out.
  final Set<LogSpyBuiltInItem> hiddenMenuItems;

  /// Every text of the UI, and its direction.
  final LogSpyStrings strings;

  /// Opens the viewer from a keyboard, for example
  /// `SingleActivator(LogicalKeyboardKey.keyL, control: true, shift: true)`.
  /// Needs `LogSpy.overlay`. Other keys are not touched.
  final ShortcutActivator? openShortcut;

  /// Open the viewer by holding two fingers still on the screen for a moment.
  /// Needs `LogSpy.overlay`. The app gets every other touch as usual.
  final bool openWithTwoFingerHold;

  /// When true, calling `LogSpy.triggerShake()` opens the on-device viewer
  /// (or calls [onShake] when provided). Lets apps wire any accelerometer
  /// plugin without adding a native sensor dependency to `logspy`.
  final bool openOnShake;

  /// When true, calling `LogSpy.triggerShake()` opens the issue screenshot
  /// reporter sheet instead of the log viewer (unless [onShake] is set).
  final bool reportIssueOnShake;

  /// Optional callback invoked by `LogSpy.triggerShake()`. When null and
  /// [openOnShake] is true, opens the on-device viewer.
  final VoidCallback? onShake;
}

/// What the floating button knows, for [LogSpyButton.builder].
@immutable
class LogSpyButtonState {
  /// Creates a state.
  const LogSpyButtonState({
    required this.connection,
    required this.errorCount,
    required this.isTracking,
    required this.isRecording,
    this.recordingSince,
    this.newErrorCount = 0,
  });

  /// The connection to the server.
  final LogSpyConnection connection;

  /// Errors kept on the device.
  final int errorCount;

  /// Errors not seen on the Errors tab yet. The built-in button shows this.
  final int newErrorCount;

  /// Whether this device is tracked.
  final bool isTracking;

  /// Whether a recording is running.
  final bool isRecording;

  /// When the recording started, or null.
  final DateTime? recordingSince;
}

/// The floating button. It is dragged, snaps to an edge and remembers its
/// place whatever it looks like.
@immutable
class LogSpyButton {
  /// Creates the button's look.
  const LogSpyButton({
    this.label = 'LS',
    this.icon,
    this.size = 52,
    this.alignment = const Alignment(1, 0.4),
    this.idleOpacity = 1,
    this.builder,
  });

  /// Letters on the button.
  final String label;

  /// Shown instead of [label].
  final Widget? icon;

  /// Diameter of the round button. It can be touched over at least 44 logical
  /// pixels.
  final double size;

  /// Where the button is the first time. It rests on the left edge when the
  /// horizontal part is negative, else on the right one. After a drag the
  /// remembered place wins.
  final AlignmentGeometry alignment;

  /// Opacity while the button is not being touched, from 0 to 1.
  final double idleOpacity;

  /// Draws the whole button yourself; [label], [icon] and [size] are then not
  /// used. LOGSPY handles the taps and drags, so add no gestures. It is rebuilt
  /// once a second while recording. If it throws, the standard button shows.
  final Widget Function(BuildContext context, LogSpyButtonState state)? builder;
}

/// One tab of the viewer.
@immutable
class LogSpyTab {
  /// A tab of your own. Its [builder] fills the space under the tab bar.
  ///
  /// The content sits where the viewer sits. Over `LogSpy.overlay` that is above
  /// the app's Navigator, so do not use `showDialog` or `Navigator` there. If
  /// [builder] throws, the tab shows the error.
  const LogSpyTab.custom({
    required this.id,
    required String this.label,
    required IconData this.icon,
    required WidgetBuilder this.builder,
  });

  const LogSpyTab._(this.id)
      : label = null,
        icon = null,
        builder = null;

  /// Console lines.
  static const LogSpyTab console = LogSpyTab._('console');

  /// Requests.
  static const LogSpyTab network = LogSpyTab._('network');

  /// Navigation.
  static const LogSpyTab routes = LogSpyTab._('routes');

  /// Errors.
  static const LogSpyTab errors = LogSpyTab._('errors');

  /// SharedPreferences.
  static const LogSpyTab storage = LogSpyTab._('storage');

  /// Device facts and LOGSPY messages.
  static const LogSpyTab system = LogSpyTab._('system');

  /// The name of the tab in code. Custom tabs need different ids.
  final String id;

  /// Text of a custom tab. Built-in ones take theirs from `LogSpyStrings`.
  final String? label;

  /// Icon of a custom tab.
  final IconData? icon;

  /// Content of a custom tab, null for built-in ones.
  final WidgetBuilder? builder;

  /// Whether this is a tab of your own.
  bool get isCustom => builder != null;
}

/// An item of your own in the sheet.
@immutable
class LogSpyMenuItem {
  /// Creates an item.
  const LogSpyMenuItem({required this.label, required this.icon, required this.onTap});

  /// Text.
  final String label;

  /// Leading icon.
  final IconData icon;

  /// Called after the sheet has closed. An error it throws is shown as a short
  /// message and does not reach the app.
  final FutureOr<void> Function() onTap;
}

/// The parts of the sheet that `LogSpyUi.hiddenMenuItems` can leave out.
enum LogSpyBuiltInItem {
  /// The "Track this device" switch.
  tracking,

  /// Start, save and cancel a recording.
  recording,

  /// The connection line.
  status,

  /// Project, room and version.
  details,

  /// "Copy debug link".
  debugLink,

  /// The "Keep logs on this device" switch.
  keepLogs,

  /// "View logs".
  viewLogs,

  /// "Settings".
  settings,

  /// "Upload logs".
  upload,

  /// The app's actions from `LogSpy.addAction`.
  actions,
}
