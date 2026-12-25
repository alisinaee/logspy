// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/ui/theme.dart';
import 'package:logspy/src/ui/widgets.dart';

void main() {
  test('keyboard focus draws a clear ring on buttons, switches and checkboxes', () {
    for (final t in [LogSpyTheme.dark(), LogSpyTheme.light()]) {
      final data = buildLogSpyThemeData(t);
      const focused = {WidgetState.focused};
      const idle = <WidgetState>{};
      final ring = BorderSide(color: t.foreground, width: 2);

      expect(data.focusColor, t.foreground.withValues(alpha: 0.22));
      for (final style in [
        data.filledButtonTheme.style!,
        data.outlinedButtonTheme.style!,
        data.textButtonTheme.style!,
        data.iconButtonTheme.style!,
      ]) {
        expect(style.side?.resolve(focused), ring);
        expect(style.overlayColor?.resolve(focused), data.focusColor);
        expect(style.overlayColor?.resolve(idle), isNull);
      }

      expect(data.switchTheme.trackOutlineColor?.resolve(focused), t.foreground);
      expect(data.switchTheme.trackOutlineWidth?.resolve(focused), 2);
      expect(data.switchTheme.overlayColor?.resolve(focused), data.focusColor);

      expect((data.checkboxTheme.side! as WidgetStateBorderSide).resolve(focused), ring);
      expect(data.checkboxTheme.overlayColor?.resolve(focused), data.focusColor);
    }
  });
}
