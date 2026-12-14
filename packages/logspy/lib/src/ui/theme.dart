import 'package:flutter/widgets.dart';

import 'tokens.g.dart';

/// Colours for LOGSPY's on-device UI. Always dark.
@immutable
class LogSpyTheme {
  /// Creates a theme from explicit colours.
  const LogSpyTheme({
    required this.background,
    required this.card,
    required this.popover,
    required this.muted,
    required this.foreground,
    required this.mutedForeground,
    required this.border,
    required this.accent,
    required this.accentForeground,
    required this.accentText,
    required this.success,
    required this.warning,
    required this.destructive,
    required this.info,
  });

  /// The LOGSPY dark theme. Pass [accent] (and optionally [accentText], a
  /// lighter shade for text on dark surfaces) to use your own brand colour.
  factory LogSpyTheme.dark({Color? accent, Color? accentText}) {
    return LogSpyTheme(
      background: LogSpyTokens.background,
      card: LogSpyTokens.card,
      popover: LogSpyTokens.popover,
      muted: LogSpyTokens.muted,
      foreground: LogSpyTokens.foreground,
      mutedForeground: LogSpyTokens.mutedForeground,
      border: LogSpyTokens.border,
      accent: accent ?? LogSpyTokens.accent,
      accentForeground: LogSpyTokens.accentForeground,
      accentText: accentText ??
          (accent == null
              ? LogSpyTokens.accentText
              : Color.lerp(accent, const Color(0xFFFFFFFF), 0.45)!),
      success: LogSpyTokens.success,
      warning: LogSpyTokens.warning,
      destructive: LogSpyTokens.destructive,
      info: LogSpyTokens.info,
    );
  }

  /// Page background.
  final Color background;

  /// Cards and sheets.
  final Color card;

  /// Menus and dialogs.
  final Color popover;

  /// Chips, inputs and quiet surfaces.
  final Color muted;

  /// Main text.
  final Color foreground;

  /// Secondary text.
  final Color mutedForeground;

  /// Borders and dividers.
  final Color border;

  /// Brand colour for buttons and the floating button.
  final Color accent;

  /// Text on [accent].
  final Color accentForeground;

  /// Accent-coloured text on dark surfaces.
  final Color accentText;

  /// Success states, 2xx responses.
  final Color success;

  /// Warnings, slow or redirected requests.
  final Color warning;

  /// Errors and failed requests.
  final Color destructive;

  /// Info level logs.
  final Color info;
}
