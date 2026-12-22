// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'tokens.g.dart';

/// Colours, corners and fonts of LOGSPY's on-device UI. Dark by default.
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
    this.brightness = Brightness.dark,
    this.radius,
    this.fontFamily,
    this.monoFontFamily,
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

  /// The LOGSPY light theme. Text and status colours reach WCAG AA contrast
  /// whatever [accent] you pass: the text accent is darkened as far as needed,
  /// and text on [accent] is black or white.
  factory LogSpyTheme.light({Color? accent, Color? accentText}) {
    const background = Color(0xFFF7F8FA);
    const card = Color(0xFFFFFFFF);
    const muted = Color(0xFFEEF0F4);
    const surfaces = [background, card, muted];
    final brand = accent ?? const Color(0xFF7C3AED);
    return LogSpyTheme(
      brightness: Brightness.light,
      background: background,
      card: card,
      popover: card,
      muted: muted,
      foreground: const Color(0xFF151821),
      mutedForeground: const Color(0xFF4A5366),
      border: const Color(0xFF8A93A6),
      accent: brand,
      accentForeground: _onColor(brand),
      accentText: accentText ?? _readable(brand, surfaces),
      success: _readable(const Color(0xFF15803D), surfaces),
      warning: _readable(const Color(0xFFA15C00), surfaces),
      destructive: _readable(const Color(0xFFC0261C), surfaces),
      info: _readable(const Color(0xFF0369A1), surfaces),
    );
  }

  /// A theme from an app's [ColorScheme], light or dark, with text and status
  /// colours adjusted until they reach WCAG AA contrast.
  factory LogSpyTheme.fromColorScheme(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    final base = Color.alphaBlend(scheme.surface, dark ? Colors.black : Colors.white);
    final ink = _readable(Color.alphaBlend(scheme.onSurface, base), [base]);
    Color step(double amount) => Color.lerp(base, ink, amount)!;
    // A mid-toned surface leaves no room for tints: stay on it then.
    final tinted = _contrast(ink, step(0.08)) >= 5.5;
    final card = tinted ? step(0.03) : base;
    final popover = tinted ? step(0.06) : base;
    final muted = tinted ? step(0.08) : base;
    final surfaces = [base, card, popover, muted];
    Color text(Color color) => _readable(Color.alphaBlend(color, base), surfaces);
    final accent = Color.alphaBlend(scheme.primary, base);
    final onAccent = Color.alphaBlend(scheme.onPrimary, accent);
    return LogSpyTheme(
      brightness: scheme.brightness,
      background: base,
      card: card,
      popover: popover,
      muted: muted,
      foreground: text(scheme.onSurface),
      mutedForeground: text(scheme.onSurfaceVariant),
      border: Color.alphaBlend(scheme.outline, base),
      accent: accent,
      accentForeground: _contrast(onAccent, accent) >= 4.5 ? onAccent : _onColor(accent),
      accentText: text(accent),
      success: text(dark ? LogSpyTokens.success : const Color(0xFF15803D)),
      warning: text(dark ? LogSpyTokens.warning : const Color(0xFFA15C00)),
      destructive: text(scheme.error),
      info: text(dark ? LogSpyTokens.info : const Color(0xFF0369A1)),
    );
  }

  /// A copy with some fields replaced.
  LogSpyTheme copyWith({
    Color? background,
    Color? card,
    Color? popover,
    Color? muted,
    Color? foreground,
    Color? mutedForeground,
    Color? border,
    Color? accent,
    Color? accentForeground,
    Color? accentText,
    Color? success,
    Color? warning,
    Color? destructive,
    Color? info,
    Brightness? brightness,
    double? radius,
    String? fontFamily,
    String? monoFontFamily,
  }) {
    return LogSpyTheme(
      background: background ?? this.background,
      card: card ?? this.card,
      popover: popover ?? this.popover,
      muted: muted ?? this.muted,
      foreground: foreground ?? this.foreground,
      mutedForeground: mutedForeground ?? this.mutedForeground,
      border: border ?? this.border,
      accent: accent ?? this.accent,
      accentForeground: accentForeground ?? this.accentForeground,
      accentText: accentText ?? this.accentText,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      destructive: destructive ?? this.destructive,
      info: info ?? this.info,
      brightness: brightness ?? this.brightness,
      radius: radius ?? this.radius,
      fontFamily: fontFamily ?? this.fontFamily,
      monoFontFamily: monoFontFamily ?? this.monoFontFamily,
    );
  }

  /// Whether the surfaces are dark or light.
  final Brightness brightness;

  /// Corner radius of cards. Sheets, buttons, chips and fields scale with it;
  /// 0 makes them square. Null keeps LOGSPY's own corners.
  final double? radius;

  /// Font of the UI. Null keeps the platform's.
  final String? fontFamily;

  /// Font of logs, URLs and code. Null uses a monospace font of the device.
  final String? monoFontFamily;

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

  /// Accent-coloured text on the surfaces.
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

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05;
  final y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

// Black or white, whichever reads better on [fill]. One of the two is always
// at least 4.5 : 1.
Color _onColor(Color fill) =>
    _contrast(Colors.white, fill) >= _contrast(Colors.black, fill) ? Colors.white : Colors.black;

// [color], moved towards black or white until it reads on every surface, also
// on the light tint LOGSPY puts behind pills and selected chips.
Color _readable(Color color, List<Color> surfaces) {
  final target = _onColor(surfaces.first);
  var result = color;
  for (var i = 1; i <= 20; i++) {
    final ok = surfaces.every(
      (s) =>
          _contrast(result, s) >= 4.5 &&
          _contrast(result, Color.alphaBlend(result.withValues(alpha: 0.18), s)) >= 4.5,
    );
    if (ok) break;
    result = Color.lerp(color, target, i / 20)!;
  }
  return result;
}
