import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/remote_settings_schema.g.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ui/ui_harness.dart';
import 'remote_harness.dart';

LogSpyRemoteSettings _settings(Map<String, Object?> settings, [int version = 1]) =>
    LogSpyRemoteSettings.parse({
      'success': true,
      'data': {'version': version, 'settings': settings},
    })!;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(LogSpyRuntime.reset);

  test('the schema lists every text of LogSpyStrings with its English default', () {
    final source = File('lib/src/ui/strings.dart').readAsStringSync();
    final names = RegExp(r'^  final String (\w+);', multiLine: true)
        .allMatches(source)
        .map((m) => m[1]!)
        .toSet();
    expect(logspyStringDefaults.keys.toSet(), names);
    const own = LogSpyStrings();
    expect(logspyStringDefaults['copyFailed'], own.copyFailed);
    expect(logspyStringDefaults['buttonLabel'], own.buttonLabel);
    expect(logspyStringDefaults['consoleEmpty'], own.consoleEmpty);
    expect(logspyStringDefaults['storageOff'], own.storageOff);
    for (final name in names) {
      expect(source, matches(RegExp("\\b$name:\\s*pick\\(\\s*'$name',")), reason: name);
    }
  }, testOn: 'vm');

  test('every text can be overridden by its name, 500 characters long', () {
    final long = 'x' * 500;
    final settings = _settings({
      'strings': {
        'overrides': {
          for (final name in logspyStringDefaults.keys) name: long,
          'noSuchText': 'no',
        },
      },
    });
    expect(settings.strings.overrides.length, logspyStringDefaults.length);
    expect(settings.ignored, ['strings.overrides.noSuchText']);
    final look = settings.applyToUi(const LogSpyUi());
    expect(look.strings.copyFailed, long);
    expect(look.strings.messageCopied, long);
  });

  test('every theme colour can be set, and colors.accent beats accent', () {
    final settings = _settings({
      'theme': {
        'accent': '#000000',
        'colors': {
          'accent': '#112233',
          'background': '#010203',
          'info': '#040506',
          'nope': '#FFFFFF',
          'card': 'red',
        },
      },
    });
    final theme = settings.applyToUi(const LogSpyUi()).theme!;
    expect(theme.accent, const Color(0xFF112233));
    expect(theme.background, const Color(0xFF010203));
    expect(theme.info, const Color(0xFF040506));
    expect(theme.card, LogSpyTheme.dark().card);
    expect(settings.ignored, ['theme.colors.nope', 'theme.colors.card']);
    expect(LogSpyRemoteSettings.fromJson(settings.toJson())!.sameAs(settings), isTrue);
  });

  test('tracking.title renames the device and clearing it goes back', () {
    final r = LogSpyRuntime.forTest(remoteConfig, activate: true);
    r.applySettings(_settings({
      'tracking': {'title': 'Lab phone'},
    }));
    expect(r.socket.title, 'Lab phone');
    r.applySettings(_settings(const {}, 2));
    expect(r.socket.title, 'T');
    final long = _settings({
      'tracking': {'title': 'x' * 61},
    });
    expect(long.tracking.title, isNull);
  });

  test('text from the server can always be drawn', () {
    final settings = _settings({
      'tracking': {'title': 'a\uD800'},
      'ui': {'title': '\uDC00'},
      'strings': {
        'overrides': {'viewLogs': 'b\uD800'},
      },
    });
    expect(settings.tracking.title, 'a\uFFFD');
    expect(settings.ui.title, '\uFFFD');
    expect(settings.strings.overrides['viewLogs'], 'b\uFFFD');
  });

  testWidgets('server colours stay when the viewer follows the app theme', (tester) async {
    screen(tester);
    final runtime = uiRuntime();
    runtime.applySettings(_settings({
      'theme': {
        'preset': 'app',
        'colors': {'accent': '#112233'},
      },
    }));
    await tester.pumpWidget(overlayApp(runtime));
    await settle(tester);
    await tester.tap(button);
    await settle(tester);
    final context = tester.element(find.text('LOGSPY').last);
    expect(Theme.of(context).colorScheme.primary, const Color(0xFF112233));
    await finish(tester);
  });
}
