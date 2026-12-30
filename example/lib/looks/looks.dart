// ignore: deprecated_member_use
import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:logspy/logspy.dart';

import 'app_theme_look.dart';
import 'brand_look.dart';
import 'default_look.dart';
import 'embedded_look.dart';
import 'hindi_look.dart';
import 'light_look.dart';
import 'minimal_look.dart';
import 'no_button_look.dart';
import 'persian_look.dart';
import 'pill_look.dart';
import 'spanish_look.dart';
import 'tabs_look.dart';

/// One entry of the gallery.
class Look {
  const Look(this.id, this.title, this.subtitle, this.icon, this.ui);

  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final LogSpyUi ui;
}

final List<Look> looks = [
  const Look('default', 'Default', 'LOGSPY as it comes', Icons.radar_rounded, defaultLook),
  Look('brand', 'Your brand', 'Own accent, corners, logo and title', Icons.bolt_rounded, brandLook),
  Look('light', 'Light', 'The light theme', Icons.light_mode_outlined, lightLook),
  const Look(
    'app-theme',
    "Follows the app's theme",
    "Colours from the app's ColorScheme",
    Icons.palette_outlined,
    appThemeLook,
  ),
  const Look(
    'minimal',
    'Minimal button',
    'Small and faint: a dot and the error count',
    Icons.circle_outlined,
    minimalLook,
  ),
  const Look(
    'pill',
    'Pill button',
    '"Debug • 3 errors", and a recording time',
    Icons.smart_button_outlined,
    pillLook,
  ),
  const Look(
    'tabs',
    'My tabs',
    'Reordered tabs, feature flags, two menu items',
    Icons.tab_outlined,
    tabsLook,
  ),
  const Look(
    'persian',
    'Persian, right to left',
    'Every text translated',
    Icons.translate_rounded,
    persianLook,
  ),
  const Look('spanish', 'Spanish', 'Every text translated', Icons.translate_rounded, spanishLook),
  const Look('hindi', 'Hindi', 'Every text translated', Icons.translate_rounded, hindiLook),
  const Look(
    'no-button',
    'No button',
    'Ctrl+Shift+L, or hold two fingers',
    Icons.visibility_off_outlined,
    noButtonLook,
  ),
  const Look(
    'embedded',
    'Embedded viewer',
    'LogSpyViewer on your own screen',
    Icons.web_asset_rounded,
    embeddedLook,
  ),
];

/// The look in use.
final ValueNotifier<Look> currentLook = ValueNotifier(looks.first);

/// Puts [look] on the running overlay.
void applyLook(Look look) {
  currentLook.value = look;
  if (look.id != 'app-theme') appIsLight.value = false;
  LogSpy.setUi(look.ui);
}

/// The web demo's `?look=<id>`, or null.
Look? lookFromAddress() {
  if (!kIsWeb) return null;
  final id = Uri.base.queryParameters['look'];
  for (final look in looks) {
    if (look.id == id) return look;
  }
  return null;
}
