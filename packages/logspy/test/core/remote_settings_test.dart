import 'dart:convert';

import 'package:fake_async/fake_async.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/transport/room.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../transport/fake_channel.dart';
import '../ui/ui_harness.dart';
import 'remote_harness.dart';

Map<String, Object?> _envelope({
  int version = 4,
  String? updatedAt = '2026-01-02T03:04:05Z',
  String? note = 'QA rollout',
  Map<String, Object?> settings = const {},
}) =>
    {
      'code': 'success',
      'success': true,
      'data': {
        'version': version,
        'updatedAt': updatedAt,
        'note': note,
        'settings': settings,
      },
    };

Map<String, Object?> _fullSettings() => {
      'privacy': {
        'headers': ['x-internal', 'x-tenant'],
        'keys': ['iban', 'ssn'],
        'patterns': ['phone', 'iran_national_id'],
        'maxBodyBytes': 500,
        'bodyPreviewBytes': 300,
        'urlLimits': {'/big': 400, '/upload': 0, '/over': 9999},
      },
      'capture': {
        'print': false,
        'debugPrint': false,
        'errors': false,
        'network': true,
        'ioHttpClient': false,
        'routes': false,
        'storage': false,
        'ignoreUrls': ['/health', '/metrics'],
      },
      'tracking': {
        'mode': 'on-demand',
        'keepLastRun': true,
        'remoteControl': false,
        'timeZone': 'UTC+03:30',
      },
      'ui': {
        'showButton': false,
        'title': 'QA Inspector',
        'followAppTheme': true,
        'openWithTwoFingerHold': true,
        'button': {
          'label': 'QA',
          'size': 48,
          'idleOpacity': 0.5,
          'alignment': 'left-bottom',
        },
        'tabs': ['errors', 'network', 'console'],
        'hiddenMenuItems': ['debugLink', 'keepLogs'],
      },
      'theme': {
        'preset': 'light',
        'accent': '#2563EB',
        'radius': 8,
        'fontFamily': 'Inter',
        'monoFontFamily': 'JetBrainsMono',
      },
      'strings': {
        'textDirection': 'rtl',
        'overrides': {
          'viewLogs': 'Open Inspector',
          'tabConsole': 'Logs',
          'close': 'Dismiss',
          'unknownKey': 'Ignored',
        },
        'terms': {
          'page': 'Screen',
          'api': 'Request',
        },
      },
    };

Widget _customTabBody(BuildContext context) => const Text('Custom tab');
Widget _customButton(BuildContext context, LogSpyButtonState state) => const Text('Btn');

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(LogSpyRuntime.reset);

  group('endpoints', () {
    test('settings URI includes project when provided and preserves path prefix', () {
      final base = LogSpyEndpoints('example.com/logspy', ssl: true);
      expect(base.settings().toString(), 'https://example.com/logspy/api/v1/settings');
      expect(base.settings(project: '  ').toString(), 'https://example.com/logspy/api/v1/settings');
      expect(
        base.settings(project: 'mobile-qa').toString(),
        'https://example.com/logspy/api/v1/settings?project=mobile-qa',
      );
    });
  });

  group('parsing and serialization', () {
    test('parses full payload and round-trips through toJson/fromJson', () {
      final parsed = LogSpyRemoteSettings.parse(_envelope(settings: _fullSettings()))!;
      expect(parsed.version, 4);
      expect(parsed.updatedAt, '2026-01-02T03:04:05Z');
      expect(parsed.note, 'QA rollout');
      expect(parsed.privacy.headers, {'x-internal', 'x-tenant'});
      expect(parsed.privacy.keys, {'iban', 'ssn'});
      expect(parsed.privacy.patterns, {LogSpyPattern.phone, LogSpyPattern.iranNationalId});
      expect(parsed.privacy.maxBodyBytes, 500);
      expect(parsed.privacy.bodyPreviewBytes, 300);
      expect(parsed.privacy.urlLimits, {'/big': 400, '/upload': 0, '/over': 9999});
      expect(parsed.capture.print, isFalse);
      expect(parsed.capture.debugPrint, isFalse);
      expect(parsed.capture.errors, isFalse);
      expect(parsed.capture.network, isTrue);
      expect(parsed.capture.ioHttpClient, isFalse);
      expect(parsed.capture.routes, isFalse);
      expect(parsed.capture.storage, isFalse);
      expect(parsed.capture.ignoreUrls, ['/health', '/metrics']);
      expect(parsed.tracking.mode, LogSpyTracking.onDemand);
      expect(parsed.tracking.keepLastRun, isTrue);
      expect(parsed.tracking.remoteControl, isFalse);
      expect(parsed.tracking.timeZone!.offset, const Duration(hours: 3, minutes: 30));
      expect(parsed.tracking.timeZone!.label, 'UTC+03:30');
      expect(parsed.ui.showButton, isFalse);
      expect(parsed.ui.title, 'QA Inspector');
      expect(parsed.ui.followAppTheme, isTrue);
      expect(parsed.ui.openWithTwoFingerHold, isTrue);
      expect(parsed.ui.buttonLabel, 'QA');
      expect(parsed.ui.buttonSize, 48);
      expect(parsed.ui.buttonIdleOpacity, 0.5);
      expect(parsed.ui.buttonAlignment, Alignment.bottomLeft);
      expect(parsed.ui.tabs!.map((t) => t.id).toList(), ['errors', 'network', 'console']);
      expect(parsed.ui.hiddenMenuItems, {LogSpyBuiltInItem.debugLink, LogSpyBuiltInItem.keepLogs});
      expect(parsed.theme.preset, 'light');
      expect(parsed.theme.accent, const Color(0xFF2563EB));
      expect(parsed.theme.radius, 8);
      expect(parsed.theme.fontFamily, 'Inter');
      expect(parsed.theme.monoFontFamily, 'JetBrainsMono');
      expect(parsed.strings.textDirection, TextDirection.rtl);
      expect(parsed.strings.overrides['viewLogs'], 'Open Inspector');
      expect(parsed.strings.terms, {'page': 'Screen', 'api': 'Request'});

      final encoded = jsonDecode(jsonEncode(parsed.toJson()));
      final restored = LogSpyRemoteSettings.fromJson(encoded)!;
      expect(restored.sameAs(parsed), isTrue);

      final policy = parsed.toPolicy();
      expect(policy.version, 4);
      expect(policy.headers, {'x-internal', 'x-tenant'});
      expect(policy.keys, {'iban', 'ssn'});
      expect(policy.patterns, {LogSpyPattern.phone, LogSpyPattern.iranNationalId});
      expect(policy.maxBodyBytes, 500);
    });

    test('parses timeZone, alignment and color helpers safely', () {
      expect(LogSpyRemoteSettings.parseTimeZone('local')!.isLocal, isTrue);
      expect(LogSpyRemoteSettings.parseTimeZone('utc')!.offset, Duration.zero);
      expect(LogSpyRemoteSettings.parseTimeZone('UTC-05:00')!.offset, const Duration(hours: -5));
      expect(LogSpyRemoteSettings.parseTimeZone('UTC+14:00')!.label, 'UTC+14:00');
      expect(LogSpyRemoteSettings.parseTimeZone('UTC+15:00'), isNull);
      expect(LogSpyRemoteSettings.parseTimeZone('UTC+02:60'), isNull);
      expect(LogSpyRemoteSettings.parseTimeZone('EST'), isNull);

      expect(LogSpyRemoteSettings.parseAlignment('right-top'), Alignment.topRight);
      expect(LogSpyRemoteSettings.parseAlignment('right-center'), Alignment.centerRight);
      expect(LogSpyRemoteSettings.parseAlignment('right-bottom'), Alignment.bottomRight);
      expect(LogSpyRemoteSettings.parseAlignment('left-top'), Alignment.topLeft);
      expect(LogSpyRemoteSettings.parseAlignment('left-center'), Alignment.centerLeft);
      expect(LogSpyRemoteSettings.parseAlignment('left-bottom'), Alignment.bottomLeft);
      expect(LogSpyRemoteSettings.parseAlignment('center'), isNull);

      expect(LogSpyRemoteSettings.parseColor('#ff00aa'), const Color(0xFFFF00AA));
      expect(LogSpyRemoteSettings.parseColor('#fff'), isNull);
      expect(LogSpyRemoteSettings.parseColor('#FFFFFFFF'), isNull);
      expect(LogSpyRemoteSettings.parseColor('blue'), isNull);
    });

    test('ignores invalid entries and malformed envelopes without throwing', () {
      for (final bad in <Object?>[
        null,
        'html',
        {
          'success': false,
          'data': {'version': 1, 'settings': <String, Object?>{}}
        },
        {
          'success': true,
          'data': {'version': -1, 'settings': <String, Object?>{}}
        },
        {
          'success': true,
          'data': {'version': 1, 'settings': 'nope'}
        },
      ]) {
        expect(LogSpyRemoteSettings.parse(bad), isNull, reason: '$bad');
      }

      final cleaned = LogSpyRemoteSettings.parse(_envelope(
        version: 2,
        settings: {
          'privacy': {
            'headers': ['ok-header', 'bad space', '---', 12],
            'keys': ['ok_key', 'x' * 65],
            'patterns': ['jwt', 'unknown_pattern'],
            'maxBodyBytes': -10,
            'bodyPreviewBytes': 99999999,
            'urlLimits': {'': 10, '/ok': 100, '/bad': -1},
          },
          'capture': {
            'print': 'yes',
            'ignoreUrls': ['', '   ', '/valid', '/valid'],
          },
          'tracking': {
            'mode': 'invalid',
            'timeZone': 'Mars/Olympus',
          },
          'ui': {
            'title': 't' * 49,
            'button': {
              'label': 'TOOLONG',
              'size': 200,
              'idleOpacity': 0.01,
              'alignment': 'middle',
            },
            'tabs': ['unknown', 'network', 'network'],
            'hiddenMenuItems': ['ghost', 'upload'],
          },
          'theme': {
            'preset': 'neon',
            'accent': 'not-a-color',
            'radius': 99,
            'fontFamily': '',
          },
          'strings': {
            'textDirection': 'auto',
            'overrides': {'bad key': 'x', 'close': '', 'done': 'OK'},
            'terms': {'': 'x', 'page': 'View'},
          },
        },
      ))!;
      expect(cleaned.privacy.headers, {'ok-header'});
      expect(cleaned.privacy.keys, {'ok_key'});
      expect(cleaned.privacy.patterns, {LogSpyPattern.jwt});
      expect(cleaned.privacy.maxBodyBytes, isNull);
      expect(cleaned.privacy.bodyPreviewBytes, isNull);
      expect(cleaned.privacy.urlLimits, {'/ok': 100});
      expect(cleaned.capture.print, isNull);
      expect(cleaned.capture.ignoreUrls, ['/valid']);
      expect(cleaned.tracking.mode, isNull);
      expect(cleaned.tracking.timeZone, isNull);
      expect(cleaned.ui.title, isNull);
      expect(cleaned.ui.buttonLabel, isNull);
      expect(cleaned.ui.buttonSize, isNull);
      expect(cleaned.ui.buttonIdleOpacity, isNull);
      expect(cleaned.ui.buttonAlignment, isNull);
      expect(cleaned.ui.tabs, [LogSpyTab.network]);
      expect(cleaned.ui.hiddenMenuItems, {LogSpyBuiltInItem.upload});
      expect(cleaned.theme.preset, isNull);
      expect(cleaned.theme.accent, isNull);
      expect(cleaned.theme.radius, isNull);
      expect(cleaned.theme.fontFamily, isNull);
      expect(cleaned.strings.textDirection, isNull);
      expect(cleaned.strings.overrides, {'done': 'OK'});
      expect(cleaned.strings.terms, {'page': 'View'});
    });

    test('fetch rejects oversize bodies, 404s, and errors cleanly', () async {
      for (final handler in [
        (http.Request _) async => http.Response('missing', 404),
        (http.Request _) async => http.Response('x' * (LogSpyRemoteSettings.maxAnswer + 1), 200),
        (http.Request _) async => http.Response('not json', 200),
        (http.Request _) async => throw const FormatException('boom'),
      ]) {
        final result = await LogSpyRemoteSettings.fetch(
          MockClient(handler),
          Uri.parse('http://srv:1/api/v1/settings'),
        );
        expect(result, isNull);
      }
    });
  });

  group('security merge invariants', () {
    test('applyToCapture enforces strictest-wins and preserves redactors', () {
      String? customRedactor(String body, Uri url) => body;
      String? consoleRedactor(String text) => text;
      final own = LogSpyCapture(
        print: true,
        debugPrint: true,
        errors: true,
        network: true,
        ioHttpClient: true,
        routes: true,
        storage: false,
        maxBodyBytes: 1000,
        bodyPreviewBytes: 800,
        urlLimits: const {'/big': 5000, '/small': 10},
        ignoreUrls: const ['/app-ignore'],
        redactor: customRedactor,
        consoleRedactor: consoleRedactor,
      );

      expect(LogSpyRemoteSettings.none.applyToCapture(own), same(own));

      final remote = LogSpyRemoteSettings.parse(_envelope(settings: {
        'privacy': {
          'headers': ['x-extra'],
          'keys': ['iban'],
          'patterns': ['phone'],
          'maxBodyBytes': 500,
          'bodyPreviewBytes': 900,
          'urlLimits': {'/big': 600, '/small': 200, '/new': 300},
        },
        'capture': {
          'print': false,
          'routes': false,
          'storage': true,
          'ignoreUrls': ['/server-ignore', '/app-ignore'],
        },
      }))!;
      final merged = remote.applyToCapture(own);
      expect(merged.redactHeaders, containsAll({'authorization', 'x-extra'}));
      expect(merged.redactBodyKeys, containsAll({'password', 'iban'}));
      expect(merged.redactQueryParams, contains('iban'));
      expect(merged.redactPatterns, containsAll({LogSpyPattern.jwt, LogSpyPattern.phone}));
      expect(merged.maxBodyBytes, 500);
      expect(merged.bodyPreviewBytes, 500);
      expect(merged.urlLimits, {'/big': 500, '/small': 10, '/new': 300});
      expect(merged.ignoreUrls, ['/app-ignore', '/server-ignore']);
      expect(merged.print, isFalse);
      expect(merged.routes, isFalse);
      expect(merged.storage, isFalse, reason: 'cannot re-enable app storage: false');
      expect(merged.redactor, same(customRedactor));
      expect(merged.consoleRedactor, same(consoleRedactor));

      final looser = LogSpyRemoteSettings.parse(_envelope(settings: {
        'privacy': {'maxBodyBytes': 50000, 'bodyPreviewBytes': 40000},
        'capture': {'storage': false},
      }))!;
      final mergedLooser = looser.applyToCapture(const LogSpyCapture(
        maxBodyBytes: 1000,
        bodyPreviewBytes: 250,
        storage: true,
      ));
      expect(mergedLooser.maxBodyBytes, 1000);
      expect(mergedLooser.bodyPreviewBytes, 250);
      expect(mergedLooser.storage, isFalse);
    });

    test('effectiveRemoteControl, effectiveTimeZone and effectiveShowButton', () {
      final disableControl = LogSpyRemoteSettings.parse(_envelope(settings: {
        'tracking': {'remoteControl': false, 'timeZone': 'utc'},
        'ui': {'showButton': false},
      }))!;
      expect(disableControl.effectiveRemoteControl(true), isFalse);
      expect(disableControl.effectiveRemoteControl(false), isFalse);
      expect(disableControl.effectiveTimeZone(LogSpyTimeZone.local), LogSpyTimeZone.utc);
      expect(disableControl.effectiveShowButton(true, true), isFalse);

      final enableControl = LogSpyRemoteSettings.parse(_envelope(settings: {
        'tracking': {'remoteControl': true},
        'ui': {'showButton': true},
      }))!;
      expect(enableControl.effectiveRemoteControl(false), isFalse, reason: 'respects app false');
      expect(enableControl.effectiveRemoteControl(true), isTrue);
      expect(enableControl.effectiveShowButton(false, false), isTrue, reason: 'admin override');

      expect(LogSpyRemoteSettings.none.effectiveShowButton(true, false), isFalse);
      expect(LogSpyRemoteSettings.none.effectiveShowButton(false, true), isFalse);
      expect(LogSpyRemoteSettings.none.effectiveShowButton(true, true), isTrue);
    });
  });

  group('UI, theme and strings merging', () {
    test('applyToUi merges fields while preserving Dart callbacks, widgets and custom tabs', () {
      const logo = Icon(Icons.bolt);
      const icon = Icon(Icons.bug_report);
      const shortcut = SingleActivator(LogicalKeyboardKey.keyL, control: true);
      final customTab = const LogSpyTab.custom(
        id: 'flags',
        label: 'Flags',
        icon: Icons.flag,
        builder: _customTabBody,
      );
      final menuItem = LogSpyMenuItem(label: 'Own', icon: Icons.star, onTap: () {});
      final base = LogSpyUi(
        title: 'App',
        logo: logo,
        button: const LogSpyButton(icon: icon, builder: _customButton),
        tabs: [LogSpyTab.console, customTab],
        menuItems: [menuItem],
        hiddenMenuItems: const {LogSpyBuiltInItem.actions},
        openShortcut: shortcut,
        strings: const LogSpyStrings(terms: {'keep': 'Yes', 'page': 'Old'}),
      );
      final remote = LogSpyRemoteSettings.parse(_envelope(settings: {
        'ui': {
          'showButton': false,
          'title': 'Remote Title',
          'openWithTwoFingerHold': true,
          'button': {'label': 'RT', 'size': 44, 'idleOpacity': 0.7, 'alignment': 'left-top'},
          'tabs': ['errors', 'network'],
          'hiddenMenuItems': ['upload'],
        },
        'theme': {
          'preset': 'light',
          'accent': '#2563EB',
          'radius': 6,
          'fontFamily': 'Inter',
          'monoFontFamily': 'FiraCode',
        },
        'strings': {
          'textDirection': 'rtl',
          'overrides': {'viewLogs': 'Inspect', 'unknown': 'Nope'},
          'terms': {'page': 'New'},
        },
      }))!;

      final merged = remote.applyToUi(base);
      expect(merged.showButton, isFalse);
      expect(merged.title, 'Remote Title');
      expect(merged.logo, same(logo));
      expect(merged.menuItems, [menuItem]);
      expect(merged.openShortcut, same(shortcut));
      expect(merged.openWithTwoFingerHold, isTrue);
      expect(merged.button.label, 'RT');
      expect(merged.button.size, 44);
      expect(merged.button.idleOpacity, 0.7);
      expect(merged.button.alignment, Alignment.topLeft);
      expect(merged.button.icon, same(icon));
      expect(merged.button.builder, same(_customButton));
      expect(merged.tabs!.map((t) => t.id).toList(), ['errors', 'network', 'flags']);
      expect(merged.tabs!.last.isCustom, isTrue);
      expect(merged.hiddenMenuItems, {LogSpyBuiltInItem.actions, LogSpyBuiltInItem.upload});
      expect(merged.followAppTheme, isFalse);
      expect(merged.theme!.brightness, Brightness.light);
      expect(merged.theme!.accent, const Color(0xFF2563EB));
      expect(merged.theme!.radius, 6);
      expect(merged.theme!.fontFamily, 'Inter');
      expect(merged.theme!.monoFontFamily, 'FiraCode');
      expect(merged.strings.textDirection, TextDirection.rtl);
      expect(merged.strings.viewLogs, 'Inspect');
      expect(merged.strings.close, 'Close');
      expect(merged.strings.terms, {'keep': 'Yes', 'page': 'New'});

      final appPreset = LogSpyRemoteSettings.parse(_envelope(settings: {
        'theme': {'preset': 'app', 'radius': 4},
      }))!;
      final appMerged = appPreset.applyToUi(base);
      expect(appMerged.followAppTheme, isTrue);
      expect(appMerged.theme!.radius, 4);
    });

    test('LogSpyStrings.withOverrides supports curated keys and ignores unknown keys', () {
      const base = LogSpyStrings(terms: {'a': '1'});
      final updated = base.withOverrides(
        textDirection: TextDirection.rtl,
        overrides: {
          'close': 'C',
          'back': 'B',
          'cancel': 'X',
          'done': 'D',
          'copy': 'Cp',
          'trackDevice': 'Td',
          'startRecording': 'Sr',
          'saveRecording': 'Sv',
          'copyDebugLink': 'Dl',
          'keepLogs': 'Kl',
          'viewLogs': 'Vl',
          'settings': 'St',
          'uploadLogs': 'Ul',
          'actions': 'Ac',
          'noteHint': 'Nh',
          'upload': 'Up',
          'tabConsole': 'T1',
          'tabNetwork': 'T2',
          'tabRoutes': 'T3',
          'tabErrors': 'T4',
          'tabStorage': 'T5',
          'tabSystem': 'T6',
          'search': 'Q',
          'clear': 'Cl',
          'refresh': 'Rf',
          'copyCurl': 'Cc',
          'downloadAll': 'Da',
          'downloadTab': 'Dt',
          'copyAll': 'Ca',
          'notAKey': 'Ignored',
        },
        terms: {'b': '2'},
      );
      expect(updated.textDirection, TextDirection.rtl);
      expect(updated.close, 'C');
      expect(updated.back, 'B');
      expect(updated.cancel, 'X');
      expect(updated.done, 'D');
      expect(updated.copy, 'Cp');
      expect(updated.trackDevice, 'Td');
      expect(updated.startRecording, 'Sr');
      expect(updated.saveRecording, 'Sv');
      expect(updated.copyDebugLink, 'Dl');
      expect(updated.keepLogs, 'Kl');
      expect(updated.viewLogs, 'Vl');
      expect(updated.settings, 'St');
      expect(updated.uploadLogs, 'Ul');
      expect(updated.actions, 'Ac');
      expect(updated.noteHint, 'Nh');
      expect(updated.upload, 'Up');
      expect(updated.tabConsole, 'T1');
      expect(updated.tabNetwork, 'T2');
      expect(updated.tabRoutes, 'T3');
      expect(updated.tabErrors, 'T4');
      expect(updated.tabStorage, 'T5');
      expect(updated.tabSystem, 'T6');
      expect(updated.search, 'Q');
      expect(updated.clear, 'Cl');
      expect(updated.refresh, 'Rf');
      expect(updated.copyCurl, 'Cc');
      expect(updated.downloadAll, 'Da');
      expect(updated.downloadTab, 'Dt');
      expect(updated.copyAll, 'Ca');
      expect(updated.terms, {'a': '1', 'b': '2'});
      expect(updated.copyFailed, base.copyFailed);
    });

    testWidgets('overlay updates button visibility, label and title live on applySettings',
        (tester) async {
      screen(tester);
      final runtime = uiRuntime();
      await tester.pumpWidget(overlayApp(runtime));
      await settle(tester);
      expect(button, findsOneWidget);
      expect(find.text('LS'), findsOneWidget);

      runtime.applySettings(LogSpyRemoteSettings.parse(_envelope(settings: {
        'ui': {
          'title': 'Live QA',
          'button': {'label': 'LQ'},
        },
        'strings': {
          'overrides': {'viewLogs': 'Inspect Now'},
        },
      }))!);
      await settle(tester);
      expect(find.text('LQ'), findsOneWidget);

      await tester.tap(button);
      await settle(tester);
      expect(find.text('Live QA'), findsOneWidget);
      expect(find.text('Inspect Now'), findsOneWidget);

      runtime.applySettings(LogSpyRemoteSettings.parse(_envelope(
        version: 5,
        settings: {
          'ui': {'showButton': false},
        },
      ))!);
      await settle(tester);
      expect(button, findsNothing);
      await finish(tester);
    });
  });

  group('runtime caching, fallback, privacy rewrite and tracking mode', () {
    test('caches fetched settings in SharedPreferences and restores on next start', () async {
      final asked = <Uri>[];
      final r1 = LogSpyRuntime.forTest(
        remoteConfig,
        activate: true,
        httpClient: MockClient((request) async {
          asked.add(request.url);
          if (request.url.path == '/api/v1/settings') {
            return http.Response(jsonEncode(_envelope(version: 7, settings: _fullSettings())), 200);
          }
          return http.Response('{}', 404);
        }),
      );
      await r1.refreshSettings();
      expect(asked.single.queryParameters['project'], 'proj');
      expect(r1.remoteSettings.version, 7);
      expect(r1.roomTags()['privacy'], '7');
      expect(r1.roomTags()['settings'], '7');

      final prefs = await SharedPreferences.getInstance();
      final cachedRaw = prefs.getString(LogSpyRemoteSettings.prefsKey);
      expect(cachedRaw, isNotNull);

      LogSpyRuntime.reset();
      final r2 = LogSpyRuntime.forTest(remoteConfig, activate: true);
      await r2.loadCachedSettings();
      expect(r2.remoteSettings.version, 7);
      expect(r2.look.title, 'QA Inspector');
      expect(r2.capture.ignoreUrls, ['/health', '/metrics']);
      expect(r2.timeZone.label, 'UTC+03:30');
      expect(r2.remoteControl, isFalse);
      expect(r2.tracking.value, isFalse);
    });

    test('falls back to /api/v1/privacy-policy when /api/v1/settings returns 404', () async {
      final asked = <String>[];
      final r = LogSpyRuntime.forTest(
        remoteConfig,
        activate: true,
        httpClient: MockClient((request) async {
          asked.add(request.url.path);
          if (request.url.path == '/api/v1/settings') return http.Response('not found', 404);
          if (request.url.path == '/api/v1/privacy-policy') {
            return http.Response(
              jsonEncode({
                'success': true,
                'data': {
                  'version': 3,
                  'headers': ['x-legacy'],
                  'keys': ['iban'],
                  'patterns': <String>[],
                },
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      );
      await r.refreshSettings();
      expect(asked, ['/api/v1/settings', '/api/v1/privacy-policy']);
      expect(r.effectivePolicyVersion, 3);
      expect(r.remoteSettings.version, 0);
      expect(r.roomTags()['privacy'], '3');
      expect(r.roomTags()['settings'], '0');
      expect(r.capture.redactHeaders, contains('x-legacy'));
      expect(r.capture.redactBodyKeys, contains('iban'));
    });

    test('applies live privacy rewrite, network ignoreUrls, and preserves manual tracking toggle',
        () async {
      var lookEvents = 0;
      final channel = FakeChannel();
      final r = LogSpyRuntime.forTest(
        remoteConfig,
        activate: true,
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/v1/room/create') {
            return http.Response('{"data":{"address":"room-1","name":"n"}}', 200);
          }
          return http.Response('{}', 404);
        }),
        channelFactory: (_) => channel,
      );
      r.lookChanges.addListener(() => lookEvents++);

      r.socket.start('device');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      LogSpy.log('iban: IR9999', data: {'iban': 'IR9999'});
      final settings = LogSpyRemoteSettings.parse(_envelope(
        version: 2,
        settings: {
          'privacy': {
            'keys': ['iban'],
          },
          'capture': {
            'ignoreUrls': ['/skip'],
          },
          'tracking': {
            'mode': 'on-demand',
          },
          'ui': {
            'title': 'Renamed',
          },
        },
      ))!;
      r.applySettings(settings);
      await Future<void>.delayed(Duration.zero);
      expect(lookEvents, 1);
      expect(r.tracking.value, isFalse);
      expect(r.accepting, isFalse);
      expect(r.network.wants(Uri.parse('https://api.test/skip')), isFalse);

      // Flush rewritten socket history and check that IR9999 was scrubbed.
      channel.serverSend({
        'type': 'connect',
        'content': {
          'selfConnection': self,
          'roomConnections': [self],
        },
      });
      channel.serverSend({
        'type': 'message',
        'content': {
          'data': {'type': 'debugger-online', 'data': null},
          'from': panel,
          'to': self,
        },
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final flushed = channel.sentOf('message').map(jsonEncode).join();
      expect(flushed, contains('<redacted>'));
      expect(flushed, isNot(contains('IR9999')));

      // Manual toggle wins and is not clobbered by later refreshes.
      r.setTracking(true);
      expect(r.tracking.value, isTrue);
      r.applySettings(LogSpyRemoteSettings.parse(_envelope(
        version: 3,
        settings: {
          'tracking': {'mode': 'on-demand'},
          'ui': {'title': 'Renamed Again'},
        },
      ))!);
      await Future<void>.delayed(Duration.zero);
      expect(r.tracking.value, isTrue);
      expect(lookEvents, 2);
    });
  });

  group('/settings commands', () {
    test('/settings reads summary, /settings reload fetches, and remoteControl gates reload', () {
      fakeAsync((async) {
        var version = 2;
        late FakeChannel channel;
        final runtime = LogSpyRuntime.forTest(
          remoteConfig,
          activate: true,
          httpClient: MockClient((request) async {
            if (request.url.path == '/api/v1/settings') {
              return http.Response(
                jsonEncode(_envelope(
                  version: version,
                  settings: {
                    'ui': {'title': 'Cmd QA'},
                    if (version == 3) 'tracking': {'remoteControl': false},
                  },
                )),
                200,
              );
            }
            return http.Response(
              jsonEncode({
                'data': {'address': 'room-1', 'name': 'n'}
              }),
              200,
            );
          }),
          channelFactory: (_) => channel = FakeChannel(),
        );
        runtime.socket.start('device');
        async.flushMicrotasks();
        channel.serverSend({
          'type': 'connect',
          'content': {
            'selfConnection': self,
            'roomConnections': [self],
          },
        });

        List<String> replies() => [
              for (final frame in channel.sentOf('message'))
                if (((frame['content']! as Map)['data']! as Map)['type'] == 'console')
                  ((((frame['content']! as Map)['data']! as Map)['data']! as Map)['logs']! as List)
                      .map((a) => (a as Map)['value'])
                      .join(' '),
            ];

        runtime.commands.handle('/help', panel);
        runtime.commands.handle('/settings', panel);
        runtime.commands.handle('/settings reload', panel);
        async.flushMicrotasks();
        expect(runtime.remoteSettings.version, 2);
        expect(runtime.settingsSummary, contains('Settings: v2'));
        expect(runtime.settingsSummary, contains('Privacy: v2'));
        expect(runtime.settingsSummary, contains('ui.title=Cmd QA'));
        expect(replies().last, 'Settings reloaded: v2 (privacy v2).');

        // Turn remoteControl off from server v3.
        version = 3;
        runtime.commands.handle('/settings reload', panel);
        async.flushMicrotasks();
        expect(runtime.remoteSettings.version, 3);
        expect(runtime.remoteControl, isFalse);
        expect(runtime.roomTags().containsKey('tracking'), isFalse);

        // Reload is now blocked, read-only /settings still works.
        version = 4;
        runtime.commands.handle('/settings reload', panel);
        runtime.commands.handle('/settings', panel);
        async.flushMicrotasks();
        expect(runtime.remoteSettings.version, 3);
        final list = replies();
        expect(list[list.length - 2], 'This app has turned remote control off.');
        expect(list.last, contains('Settings: v3'));
      });
    });

    test('/settings replies match expectations over Remote harness', () {
      fakeAsync((async) {
        final r = Remote(config: remoteConfig.copyWith(remoteControl: false));
        r.connect();
        async.flushMicrotasks();
        r.join();
        r.command('/help');
        r.command('/settings');
        r.command('/settings reload');
        async.flushMicrotasks();
        expect(r.replyTexts[0], contains('/settings - active remote settings and overrides'));
        expect(r.replyTexts[0], contains('/settings reload - fetch settings from the server'));
        expect(r.replyTexts[1], contains('Settings: v0'));
        expect(r.replyTexts[1], contains('Overrides: none'));
        expect(r.replyTexts[2], 'This app has turned remote control off.');
      });
    });
  });
}
