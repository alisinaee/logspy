@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/cli/plist_edit.dart';
import 'package:logspy/src/cli/setup.dart';

import 'fixtures.dart';

Future<(int, String)> setup(Directory dir, List<String> args,
    {bool terminal = true, String? answer, Map<String, String>? env}) async {
  final out = StringBuffer();
  final code = await runSetup(
    args,
    out: out,
    projectDir: dir.path,
    environment: env ?? const {},
    hasTerminal: terminal,
    readLine: () => answer,
  );
  return (code, out.toString());
}

/// True when [updated] is [original] with whole lines added and nothing else.
bool onlyInsertions(String original, String updated) {
  final o = original.split('\n');
  final u = updated.split('\n');
  var i = 0;
  for (final line in u) {
    if (i < o.length && line == o[i]) i++;
  }
  return i == o.length;
}

void main() {
  late Directory dir;
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('--check reports missing items, exits 1 and writes nothing', () async {
    dir = makeProject();
    final before = snapshot(dir);
    final (code, out) = await setup(dir, ['--check']);
    expect(code, 1);
    expect(out, contains('+ android/app/src/main/AndroidManifest.xml: add INTERNET permission'));
    expect(out, contains('usesCleartextTraffic="true" (debug builds only)'));
    expect(out, contains('add NSLocalNetworkUsageDescription'));
    expect(out, contains('add com.apple.security.network.client'));
    expect(out, contains('flutter pub add logspy'));
    expect(out, contains("import 'package:logspy/logspy.dart';"));
    expect(out, contains('LogSpy.run(() => runApp(const MyApp()));'));
    expect(out, contains('served over https'));
    expect(out, contains('Run: flutter run --dart-define=LOGSPY_ENABLED=true\n'));
    expect(out, contains('add --dart-define=LOGSPY_SERVER=<host:port>'));
    expect(snapshot(dir), before);
  });

  test('--yes applies edits, a second run changes nothing', () async {
    dir = makeProject(withLogspy: true);
    final original = snapshot(dir);
    final (code, out) = await setup(dir, ['--yes', '--server', '192.168.1.4:6752']);
    expect(code, 0);
    expect(out, contains('updated android/app/src/main/AndroidManifest.xml'));
    expect(out, contains('LOGSPY_SERVER=192.168.1.4:6752'));

    final main = read(dir, 'android/app/src/main/AndroidManifest.xml');
    expect(
        main,
        contains(
            '    <uses-permission android:name="android.permission.INTERNET"/>\n    <application'));
    final debug = read(dir, 'android/app/src/debug/AndroidManifest.xml');
    expect(debug, contains('    <application android:usesCleartextTraffic="true"/>\n</manifest>'));
    expect(read(dir, 'android/app/src/profile/AndroidManifest.xml'),
        contains('usesCleartextTraffic="true"'));
    final ios = read(dir, 'ios/Runner/Info.plist');
    expect(
        ios,
        contains(
            '\t<key>NSLocalNetworkUsageDescription</key>\n\t<string>Connects to the LOGSPY debug server on your network.</string>\n'));
    expect(
        ios,
        contains(
            '\t<key>NSAppTransportSecurity</key>\n\t<dict>\n\t\t<key>NSAllowsLocalNetworking</key>\n\t\t<true/>\n\t</dict>\n'));
    expect(read(dir, 'macos/Runner/DebugProfile.entitlements'),
        contains('\t<key>com.apple.security.network.client</key>\n\t<true/>\n'));
    expect(read(dir, 'macos/Runner/Release.entitlements'),
        contains('com.apple.security.network.client'));
    expect(read(dir, 'macos/Runner/Info.plist'), contains('NSAllowsLocalNetworking'));
    expect(read(dir, 'macos/Runner/Info.plist'), isNot(contains('NSLocalNetworkUsageDescription')));

    // Existing content and indentation are kept: only whole lines were added.
    original.forEach((path, text) {
      expect(onlyInsertions(text, File(path).readAsStringSync()), isTrue, reason: path);
    });

    final afterFirst = snapshot(dir);
    final (code2, out2) = await setup(dir, ['--yes', '--server', '192.168.1.4:6752']);
    expect(code2, 0);
    expect(out2, contains('Nothing to change.'));
    expect(snapshot(dir), afterFirst);
    final (code3, out3) = await setup(dir, ['--check']);
    expect(code3, 0);
    expect(out3, isNot(contains('+ ')));
    expect(out3, contains('Everything is in place.'));
  });

  test('the main manifest never gets cleartext', () async {
    dir = makeProject(withLogspy: true);
    await setup(dir, ['--yes']);
    final main = read(dir, 'android/app/src/main/AndroidManifest.xml');
    // The only mention is the comment that was already in the fixture.
    expect('usesCleartextTraffic'.allMatches(main).length, 1);
    expect(main, contains('<!-- <application android:usesCleartextTraffic'));
  });

  test('warns when the main manifest already allows cleartext', () async {
    dir = makeProject(withLogspy: true);
    final f = File('${dir.path}/android/app/src/main/AndroidManifest.xml');
    f.writeAsStringSync(mainManifest.replaceFirst(
        '<application\n', '<application\n        android:usesCleartextTraffic="true"\n'));
    final (_, out) = await setup(dir, ['--check']);
    expect(
        out, contains('! android/app/src/main/AndroidManifest.xml: usesCleartextTraffic is true'));
  });

  test('creates missing debug and profile manifests in the standard shape', () async {
    dir = makeProject(withLogspy: true, platforms: ['android'], debugManifests: false);
    final (_, out) = await setup(dir, ['--check']);
    expect(out, contains('create file with usesCleartextTraffic'));
    await setup(dir, ['--yes']);
    final debug = read(dir, 'android/app/src/debug/AndroidManifest.xml');
    expect(debug, startsWith('<manifest xmlns:android='));
    expect(debug, contains('<uses-permission android:name="android.permission.INTERNET"/>'));
    expect(debug, contains('    <application android:usesCleartextTraffic="true"/>'));
    expect(File('${dir.path}/android/app/src/profile/AndroidManifest.xml').existsSync(), isTrue);
  });

  test('sets the attribute on an existing application element', () async {
    dir = makeProject(withLogspy: true, platforms: ['android']);
    File('${dir.path}/android/app/src/debug/AndroidManifest.xml')
        .writeAsStringSync('<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n'
            '    <application android:label="x"/>\n'
            '</manifest>\n');
    await setup(dir, ['--yes']);
    expect(read(dir, 'android/app/src/debug/AndroidManifest.xml'),
        contains('<application android:usesCleartextTraffic="true" android:label="x"/>'));
  });

  group('ATS arbitrary loads', () {
    String withAts(String entries) => iosInfoPlist.replaceFirst('\t<key>CFBundleName</key>',
        '\t<key>NSAppTransportSecurity</key>\n\t<dict>\n$entries\t</dict>\n\t<key>CFBundleName</key>');

    test('already allowed: NSAllowsLocalNetworking is not added', () async {
      dir = makeProject(withLogspy: true, platforms: ['ios', 'macos']);
      final plist = withAts('\t\t<key>NSAllowsArbitraryLoads</key>\n\t\t<true/>\n');
      final ios = File('${dir.path}/ios/Runner/Info.plist')..writeAsStringSync(plist);
      final mac = File('${dir.path}/macos/Runner/Info.plist')..writeAsStringSync(plist);
      final (_, out) = await setup(dir, ['--yes', '--server', 'debug.example.com:1']);
      expect(out, contains('already allowed by NSAllowsArbitraryLoads'));
      expect(ios.readAsStringSync(), isNot(contains('NSAllowsLocalNetworking')));
      expect(ios.readAsStringSync(), isNot(contains('NSExceptionDomains')));
      expect(mac.readAsStringSync(), plist);
      // doctor uses the same plan.
      expect(planSetup(dir.path).hasMissing, isFalse);
    });

    test('ignored by iOS because of another key: local networking is still added', () async {
      dir = makeProject(withLogspy: true, platforms: ['ios']);
      final f = File('${dir.path}/ios/Runner/Info.plist')
        ..writeAsStringSync(withAts('\t\t<key>NSAllowsArbitraryLoads</key>\n\t\t<true/>\n'
            '\t\t<key>NSAllowsArbitraryLoadsInWebContent</key>\n\t\t<true/>\n'));
      await setup(dir, ['--yes']);
      expect(f.readAsStringSync(), contains('NSAllowsLocalNetworking'));
    });
  });

  group('cleartext values', () {
    const rel = 'android/app/src/debug/AndroidManifest.xml';
    String variant(String attribute) =>
        '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <application $attribute/>\n'
        '</manifest>\n';

    for (final value in [r'"${cleartext}"', '"@bool/cleartext"', r"'${cleartext}'"]) {
      test('$value is left alone and reported', () async {
        dir = makeProject(withLogspy: true, platforms: ['android']);
        final text = variant('android:usesCleartextTraffic=$value');
        File('${dir.path}/$rel').writeAsStringSync(text);
        final (_, out) = await setup(dir, ['--yes']);
        expect(read(dir, rel), text);
        expect(out,
            contains('! $rel: usesCleartextTraffic is ${value.substring(1, value.length - 1)}'));
        expect(out, contains('Check that it is true'));
        expect(planSetup(dir.path).hasMissing, isFalse);
      });
    }

    test("single quoted 'true' is already right", () async {
      dir = makeProject(withLogspy: true, platforms: ['android']);
      final text = variant("android:usesCleartextTraffic='true'");
      File('${dir.path}/$rel').writeAsStringSync(text);
      await setup(dir, ['--yes']);
      expect(read(dir, rel), text);
    });

    test("single quoted 'false' is replaced, not duplicated", () async {
      dir = makeProject(withLogspy: true, platforms: ['android']);
      File('${dir.path}/$rel').writeAsStringSync(variant("android:usesCleartextTraffic='false'"));
      await setup(dir, ['--yes']);
      expect('usesCleartextTraffic'.allMatches(read(dir, rel)).length, 1);
      expect(read(dir, rel), contains('android:usesCleartextTraffic="true"'));
    });

    test('a single quoted INTERNET permission is not added again', () async {
      dir = makeProject(withLogspy: true, platforms: ['android']);
      final f = File('${dir.path}/android/app/src/main/AndroidManifest.xml')
        ..writeAsStringSync(mainManifest.replaceFirst('    <application\n',
            "    <uses-permission android:name='android.permission.INTERNET'/>\n    <application\n"));
      await setup(dir, ['--yes']);
      expect('android.permission.INTERNET'.allMatches(f.readAsStringSync()).length, 1);
    });
  });

  group('main manifest sets cleartext explicitly', () {
    const debug = 'android/app/src/debug/AndroidManifest.xml';
    const profile = 'android/app/src/profile/AndroidManifest.xml';
    const replace = 'tools:replace="android:usesCleartextTraffic"';
    const xmlns = 'xmlns:tools="http://schemas.android.com/tools"';

    Directory project({String value = 'false', bool debugManifests = true}) {
      final d =
          makeProject(withLogspy: true, platforms: ['android'], debugManifests: debugManifests);
      File('${d.path}/android/app/src/main/AndroidManifest.xml').writeAsStringSync(
          mainManifest.replaceFirst(
              '<application\n', '<application\n        android:usesCleartextTraffic="$value"\n'));
      return d;
    }

    test('debug and profile override it with tools:replace, once', () async {
      dir = project();
      await setup(dir, ['--yes']);
      for (final rel in [debug, profile]) {
        final text = read(dir, rel);
        expect(replace.allMatches(text).length, 1, reason: rel);
        expect(xmlns.allMatches(text).length, 1, reason: rel);
        expect(text, contains('android:usesCleartextTraffic="true"'), reason: rel);
      }
      final after = snapshot(dir);
      final (_, out) = await setup(dir, ['--yes']);
      expect(out, contains('Nothing to change.'));
      expect(snapshot(dir), after);
    });

    test('new debug and profile manifests get it too', () async {
      dir = project(debugManifests: false);
      await setup(dir, ['--yes']);
      expect(read(dir, debug), contains(replace));
      expect(read(dir, debug), contains(xmlns));
    });

    test('merges into an existing tools:replace list', () async {
      dir = project();
      File('${dir.path}/$debug').writeAsStringSync(
          '<manifest xmlns:android="http://schemas.android.com/apk/res/android"\n'
          '    $xmlns>\n'
          "    <application android:label=\"a>b\" tools:replace='android:label'\n"
          '        android:usesCleartextTraffic="true"/>\n'
          '</manifest>\n');
      await setup(dir, ['--yes']);
      final text = read(dir, debug);
      expect(text, contains("tools:replace='android:label,android:usesCleartextTraffic'"));
      expect('tools:replace'.allMatches(text).length, 1);
      expect(xmlns.allMatches(text).length, 1);
    });

    test('not added when the main manifest says true', () async {
      dir = project(value: 'true');
      await setup(dir, ['--yes']);
      expect(read(dir, debug), isNot(contains('tools:replace')));
    });
  });

  group('main.dart order', () {
    test('warns when ensureInitialized runs before LogSpy.run', () async {
      final dir = makeProject(withLogspy: true);
      File('${dir.path}/lib/main.dart').writeAsStringSync('''
import 'package:flutter/widgets.dart';
import 'package:logspy/logspy.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LogSpy.run(() => runApp(const Placeholder()));
}
''');
      final (_, out) = await setup(dir, ['--check']);
      expect(out, contains('calls ensureInitialized() before LogSpy.run'));
    });

    test('no warning when ensureInitialized is inside LogSpy.run', () async {
      final dir = makeProject(withLogspy: true);
      File('${dir.path}/lib/main.dart').writeAsStringSync('''
import 'package:flutter/widgets.dart';
import 'package:logspy/logspy.dart';

void main() => LogSpy.run(() {
      WidgetsFlutterBinding.ensureInitialized();
      runApp(const Placeholder());
    });
''');
      final (_, out) = await setup(dir, ['--check']);
      expect(out, isNot(contains('ensureInitialized')));
    });
  });

  group('button and pages', () {
    const button = 'Add to your MaterialApp: builder: LogSpy.overlay,';
    const pages = 'navigatorObservers: [LogSpy.navigatorObserver],';

    void write(String rel, String text) => File('${dir.path}/$rel')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);

    setUp(() {
      dir = makeProject(withLogspy: true, platforms: []);
      write('lib/main.dart', mainStartOnly);
    });

    test('are hints, which do not fail the check', () async {
      final (code, out) = await setup(dir, ['--check']);
      expect(code, 0);
      expect(out, contains('button and the viewer'));
      expect(out, contains(button));
      expect(out, contains('pages'));
      expect(out, contains(pages));
      expect(out, isNot(contains('Everything is in place.')));
      expect(planSetup(dir.path).hasMissing, isFalse);
    });

    test('are found in any file under lib/', () async {
      write(
          'lib/src/app/app.dart',
          'final a = MaterialApp(builder: LogSpy.overlay,\n'
              '    navigatorObservers: [LogSpy.createNavigatorObserver()]);\n');
      final (_, out) = await setup(dir, ['--check']);
      expect(out, isNot(contains(button)));
      expect(out, isNot(contains(pages)));
      expect(out, contains('Everything is in place.'));
    });

    test('wrapBuilder and createNavigatorObserver count too', () async {
      write('lib/app.dart', 'final a = [LogSpy.wrapBuilder, LogSpy.createNavigatorObserver];\n');
      final (_, out) = await setup(dir, ['--check']);
      expect(out, contains('Everything is in place.'));
    });

    test('a viewer of your own and your own observer count too', () async {
      for (final widget in ['LogSpyViewer', 'LogSpyOverlay']) {
        write('lib/debug.dart', 'final a = [$widget(), LogSpyNavigatorObserver()];\n');
        final (_, out) = await setup(dir, ['--check']);
        expect(out, contains('Everything is in place.'), reason: widget);
      }
    });

    test('comments and linked folders do not count', () async {
      write('lib/notes.dart', '// builder: LogSpy.overlay\n  /// [LogSpyNavigatorObserver]\n');
      write('other/app.dart', 'final a = [LogSpy.overlay, LogSpy.navigatorObserver];\n');
      Link('${dir.path}/lib/linked').createSync('${dir.path}/other');
      final (_, out) = await setup(dir, ['--check']);
      expect(out, contains(button));
      expect(out, contains(pages));
    });

    test('come with the start lines when LOGSPY is not started', () async {
      write('lib/main.dart', mainWithout);
      final (code, out) = await setup(dir, ['--check']);
      expect(code, 1);
      expect(out, contains('LogSpy.run(() => runApp(const MyApp()));'));
      expect(out, contains('builder: LogSpy.overlay,'));
      expect(out, contains(pages));
    });
  });

  group('iOS exception domain', () {
    Future<String> plistFor(String server, [List<String> extra = const []]) async {
      dir = makeProject(withLogspy: true, platforms: ['ios']);
      await setup(dir, ['--yes', '--server', server, ...extra]);
      return read(dir, 'ios/Runner/Info.plist');
    }

    test('added for a named http host', () async {
      final plist = await plistFor('debug.example.com:6752');
      expect(plist, contains('<key>NSExceptionDomains</key>'));
      expect(plist, contains('<key>debug.example.com</key>'));
      expect(plist, contains('<key>NSExceptionAllowsInsecureHTTPLoads</key>'));
      // Valid and nested under NSAppTransportSecurity.
      final root = parsePlist(plist);
      final ats = dictValue(plist, root.find('NSAppTransportSecurity')!)!;
      expect(ats.find('NSAllowsLocalNetworking'), isNotNull);
      final domains = dictValue(plist, ats.find('NSExceptionDomains')!)!;
      final host = dictValue(plist, domains.find('debug.example.com')!)!;
      expect(host.find('NSExceptionAllowsInsecureHTTPLoads'), isNotNull);
    });

    test('prints a note that Info.plist is shared by release builds', () async {
      dir = makeProject(withLogspy: true, platforms: ['ios']);
      final (_, out) = await setup(dir, ['--check', '--server', 'debug.example.com']);
      expect(out, contains('shared by release builds'));
    });

    test('not added for an IP address', () async {
      expect(await plistFor('192.168.1.4:6752'), isNot(contains('NSExceptionDomains')));
    });

    test('not added for an IPv6 address', () async {
      expect(await plistFor('[fe80::1]:6752'), isNot(contains('NSExceptionDomains')));
    });

    test('not added for a .local host', () async {
      expect(await plistFor('my-mac.local:6752'), isNot(contains('NSExceptionDomains')));
    });

    test('not added with --ssl', () async {
      expect(await plistFor('debug.example.com', ['--ssl']), isNot(contains('NSExceptionDomains')));
    });

    test('not added for an https:// or wss:// address, and the app gets TLS', () async {
      for (final scheme in ['https', 'wss', 'HTTPS']) {
        dir = makeProject(withLogspy: true, platforms: ['ios']);
        final (_, out) = await setup(dir, ['--yes', '--server', '$scheme://debug.example.com/x']);
        expect(read(dir, 'ios/Runner/Info.plist'), isNot(contains('NSExceptionDomains')),
            reason: scheme);
        expect(out, contains('LOGSPY_SERVER=debug.example.com/x --dart-define=LOGSPY_SSL=true'));
      }
      expect(await plistFor('http://debug.example.com'), contains('NSExceptionDomains'));
    });

    test('not added without --server', () async {
      dir = makeProject(withLogspy: true, platforms: ['ios']);
      await setup(dir, ['--yes']);
      expect(read(dir, 'ios/Runner/Info.plist'), isNot(contains('NSExceptionDomains')));
    });

    test('LOGSPY_SERVER is used when --server is missing', () async {
      dir = makeProject(withLogspy: true, platforms: ['ios']);
      await setup(dir, ['--yes'], env: {'LOGSPY_SERVER': 'debug.example.com:1'});
      expect(read(dir, 'ios/Runner/Info.plist'), contains('debug.example.com'));
    });

    test('the second run changes nothing', () async {
      final first = await plistFor('debug.example.com:6752');
      await setup(dir, ['--yes', '--server', 'debug.example.com:6752']);
      expect(read(dir, 'ios/Runner/Info.plist'), first);
    });
  });

  test('plist edits keep an existing ATS dict and its siblings', () async {
    dir = makeProject(withLogspy: true, platforms: ['ios']);
    final f = File('${dir.path}/ios/Runner/Info.plist');
    f.writeAsStringSync(iosInfoPlist.replaceFirst('\t<key>CFBundleName</key>',
        '\t<key>NSAppTransportSecurity</key>\n\t<dict>\n\t\t<key>NSAllowsArbitraryLoads</key>\n\t\t<false/>\n\t\t<key>NSAllowsLocalNetworking</key>\n\t\t<false/>\n\t</dict>\n\t<key>CFBundleName</key>'));
    await setup(dir, ['--yes']);
    final plist = f.readAsStringSync();
    expect(plist, contains('<key>NSAllowsArbitraryLoads</key>\n\t\t<false/>'));
    expect(plist, contains('<key>NSAllowsLocalNetworking</key>\n\t\t<true/>'));
    expect('NSAllowsLocalNetworking'.allMatches(plist).length, 1);
  });

  test('plist edits keep CRLF line endings and space indentation', () async {
    dir = makeProject(withLogspy: true, platforms: ['ios']);
    final spaced = iosInfoPlist.replaceAll('\t', '    ').replaceAll('\n', '\r\n');
    final f = File('${dir.path}/ios/Runner/Info.plist')..writeAsStringSync(spaced);
    await setup(dir, ['--yes']);
    final plist = f.readAsStringSync();
    expect(plist, contains('    <key>NSLocalNetworkUsageDescription</key>\r\n    <string>'));
    expect(plist.replaceAll('\r\n', '').contains('\n'), isFalse);
    expect(plist, isNot(contains('\t')));
  });

  test('an existing usage description is left alone', () async {
    dir = makeProject(withLogspy: true, platforms: ['ios']);
    final f = File('${dir.path}/ios/Runner/Info.plist');
    f.writeAsStringSync(iosInfoPlist.replaceFirst('\t<key>CFBundleName</key>',
        '\t<key>NSLocalNetworkUsageDescription</key>\n\t<string>Mine</string>\n\t<key>CFBundleName</key>'));
    await setup(dir, ['--yes']);
    final plist = f.readAsStringSync();
    expect(plist, contains('<string>Mine</string>'));
    expect('NSLocalNetworkUsageDescription'.allMatches(plist).length, 1);
  });

  test('without a terminal and without --yes it behaves like --check', () async {
    dir = makeProject(withLogspy: true);
    final before = snapshot(dir);
    final (code, out) = await setup(dir, [], terminal: false);
    expect(code, 1);
    expect(out, contains('dart run logspy:setup --yes'));
    expect(snapshot(dir), before);
  });

  test('asks before applying', () async {
    dir = makeProject(withLogspy: true);
    final before = snapshot(dir);
    final (no, outNo) = await setup(dir, [], answer: 'n');
    expect(no, 1);
    expect(outNo, contains('Apply these changes? [y/N]'));
    expect(snapshot(dir), before);
    final (yes, _) = await setup(dir, [], answer: 'y');
    expect(yes, 0);
    expect(snapshot(dir), isNot(before));
  });

  test('only existing platform folders are planned', () async {
    dir = makeProject(withLogspy: true, platforms: ['android']);
    final (_, out) = await setup(dir, ['--check']);
    expect(out, contains('Android'));
    expect(out, isNot(contains('iOS')));
    expect(out, isNot(contains('macOS')));
  });

  test('the project check passes for a ready project', () async {
    dir = makeProject(withLogspy: true, platforms: []);
    final (code, out) = await setup(dir, ['--check']);
    expect(code, 0);
    expect(out, contains('✓ pubspec.yaml lists logspy'));
    expect(out, contains('✓ lib/main.dart starts LOGSPY'));
  });

  test('rejects a bad server address', () async {
    dir = makeProject(withLogspy: true);
    final (code, out) = await setup(dir, ['--check', '--server', 'host:abc']);
    expect(code, 64);
    expect(out, contains('Not a valid server address'));
  });
}
