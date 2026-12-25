// What the overlay and LogSpyViewer share: the resolved theme and the widgets
// LOGSPY's UI needs around it, whatever the app around them has.
// Do not give a file here a name that ends in host.dart: `flutter test
// --platform chrome` serves its own file for it, and the tests hang.
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart' show CupertinoLocalizations, DefaultCupertinoLocalizations;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/runtime.dart';
import 'theme.dart';
import 'widgets.dart';

/// The theme in use, rebuilt only when what it is made from changes, so
/// widgets below are not rebuilt for nothing.
class LogSpyThemeCache {
  Object? _from;
  ColorScheme? _scheme;
  late LogSpyTheme _theme;
  late ThemeData _data;

  /// The colours and the Material theme for the look in use now.
  (LogSpyTheme, ThemeData) resolve(BuildContext context, LogSpyRuntime runtime) {
    final look = runtime.look;
    final given = look.theme ?? runtime.config.theme;
    // Only when asked to: reading the app's theme subscribes to it.
    final scheme = look.followAppTheme && (context.findAncestorWidgetOfExactType<Theme>() != null)
        ? Theme.of(context).colorScheme
        : null;
    final from = given ?? #standard;
    if (from == _from && scheme == _scheme) return (_theme, _data);
    var theme = given ?? LogSpyTheme.dark();
    if (scheme != null) {
      theme = LogSpyTheme.fromColorScheme(scheme).copyWith(
        radius: theme.radius,
        fontFamily: theme.fontFamily,
        monoFontFamily: theme.monoFontFamily,
      );
    }
    // Also over the colours taken from the app's theme.
    theme = runtime.remoteSettings.theme.paint(theme);
    _from = from;
    _scheme = scheme;
    _theme = theme;
    _data = buildLogSpyThemeData(theme);
    return (_theme, _data);
  }
}

bool _has<T>(BuildContext context, Type type) {
  try {
    return Localizations.of<T?>(context, type) != null;
  } catch (_) {
    return false;
  }
}

/// Wraps [entry] in its own Overlay with LOGSPY's scope, theme,
/// localizations and text direction.
Widget buildLogSpyHost(
  BuildContext context, {
  required LogSpyController controller,
  required LogSpyThemeCache cache,
  required OverlayEntry entry,
  bool embedded = false,
}) {
  final runtime = controller.runtime;
  final look = runtime.look;
  final (theme, themeData) = cache.resolve(context, runtime);
  final direction =
      look.strings.textDirection ?? Directionality.maybeOf(context) ?? TextDirection.ltr;
  controller.rtl = direction == TextDirection.rtl;
  Widget layer = Overlay(initialEntries: [entry]);
  layer = LogSpyScope(
    runtime: runtime,
    theme: theme,
    ui: controller,
    look: look,
    embedded: embedded,
    child: layer,
  );
  layer = Theme(
    data: themeData,
    child: Material(type: MaterialType.transparency, child: layer),
  );
  // Escape is Back. Text fields pass it on and count on someone taking it.
  layer = Actions(
    actions: {
      DismissIntent: CallbackAction<DismissIntent>(
        onInvoke: (intent) => controller.handleBack() ? null : Actions.maybeInvoke(context, intent),
      ),
    },
    child: layer,
  );
  // Around the viewer of a page, the keys are up to the app.
  if (!embedded) {
    layer = Shortcuts(
      shortcuts: const {SingleActivator(LogicalKeyboardKey.escape): DismissIntent()},
      child: layer,
    );
  }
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
  return layer;
}
