// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/ui/theme.dart';

// WCAG 2 contrast, worked out here rather than with the code under test.
double _ratio(Color a, Color b) {
  final x = a.computeLuminance() + 0.05;
  final y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

void _expectReadable(LogSpyTheme t, String name, {bool tints = true}) {
  final texts = {
    'foreground': t.foreground,
    'mutedForeground': t.mutedForeground,
    'accentText': t.accentText,
    'success': t.success,
    'warning': t.warning,
    'destructive': t.destructive,
    'info': t.info,
  };
  final surfaces = {
    'background': t.background,
    'card': t.card,
    'popover': t.popover,
    'muted': t.muted,
  };
  for (final text in texts.entries) {
    for (final surface in surfaces.entries) {
      final why = '$name: ${text.key} on ${surface.key}';
      expect(_ratio(text.value, surface.value), greaterThanOrEqualTo(4.5), reason: why);
      if (!tints) continue;
      // Pills, chips and warning boxes tint the surface with the text colour.
      final tint = Color.alphaBlend(text.value.withValues(alpha: 0.18), surface.value);
      expect(_ratio(text.value, tint), greaterThanOrEqualTo(4.5), reason: '$why, tinted');
    }
  }
  expect(_ratio(t.accentForeground, t.accent), greaterThanOrEqualTo(4.5),
      reason: '$name: text on accent');
}

const _accents = [
  Color(0xFFFFFF00),
  Color(0xFF050505),
  Color(0xFF000000),
  Color(0xFFFFFFFF),
  Color(0xFF808080),
  Color(0xFFFF0000),
  Color(0xFF00E5FF),
  Color(0xFF8B5CF6),
];

void main() {
  test('the light theme reads, whatever the accent', () {
    _expectReadable(LogSpyTheme.light(), 'light');
    for (final accent in _accents) {
      final theme = LogSpyTheme.light(accent: accent);
      expect(theme.accent, accent);
      expect(theme.brightness, Brightness.light);
      _expectReadable(theme, 'light $accent');
    }
  });

  test('themes made from a colour scheme read', () {
    for (final brightness in Brightness.values) {
      for (final seed in _accents) {
        final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
        final theme = LogSpyTheme.fromColorScheme(scheme);
        expect(theme.brightness, brightness);
        _expectReadable(theme, '$brightness seed $seed');
      }
      for (final accent in _accents) {
        final base = brightness == Brightness.dark ? ColorScheme.dark : ColorScheme.light;
        _expectReadable(
          LogSpyTheme.fromColorScheme(base(primary: accent)),
          '$brightness primary $accent',
        );
      }
    }
    // A scheme that reads badly itself.
    _expectReadable(
      LogSpyTheme.fromColorScheme(const ColorScheme.light(
        surface: Color(0xFFFFFFFF),
        onSurface: Color(0xFFEEEEEE),
        primary: Color(0xFFFFFFF0),
        onPrimary: Color(0xFFFFFFFF),
        error: Color(0xFFFFCCCC),
      )),
      'faint scheme',
    );
    _expectReadable(
      LogSpyTheme.fromColorScheme(const ColorScheme.light(surface: Color(0xFF808080))),
      'mid grey',
      tints: false,
    );
  });

  test('copyWith replaces only what is given', () {
    final theme = LogSpyTheme.dark();
    final copy = theme.copyWith(radius: 4, monoFontFamily: 'Code');
    expect(copy.radius, 4);
    expect(copy.monoFontFamily, 'Code');
    expect(copy.accent, theme.accent);
    expect(copy.brightness, Brightness.dark);
    expect(theme.copyWith(accent: Colors.red).accent, Colors.red);
  });
}
