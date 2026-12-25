import 'dart:io';

/// Fixture files shaped like `flutter create` output.
const String mainManifest = '''<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application
        android:label="demo"
        android:name="\${applicationName}"
        android:icon="@mipmap/ic_launcher">
        <activity
            android:name=".MainActivity"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
                <category android:name="android.intent.category.LAUNCHER"/>
            </intent-filter>
        </activity>
        <meta-data
            android:name="flutterEmbedding"
            android:value="2" />
    </application>
    <!-- <application android:usesCleartextTraffic="true"/> is only a comment -->
    <queries>
        <intent>
            <action android:name="android.intent.action.PROCESS_TEXT"/>
            <data android:mimeType="text/plain"/>
        </intent>
    </queries>
</manifest>
''';

const String variantManifest =
    '''<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <!-- The INTERNET permission is required for development. Specifically,
         the Flutter tool needs it to communicate with the running application
         to allow setting breakpoints, to provide hot reload, etc.
    -->
    <uses-permission android:name="android.permission.INTERNET"/>
</manifest>
''';

const String iosInfoPlist = '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
\t<key>CFBundleName</key>
\t<string>demo</string>
\t<key>UIApplicationSceneManifest</key>
\t<dict>
\t\t<key>UIApplicationSupportsMultipleScenes</key>
\t\t<false/>
\t</dict>
\t<key>UISupportedInterfaceOrientations</key>
\t<array>
\t\t<string>UIInterfaceOrientationPortrait</string>
\t</array>
</dict>
</plist>
''';

const String macInfoPlist = '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
\t<key>CFBundleName</key>
\t<string>\$(PRODUCT_NAME)</string>
\t<key>NSPrincipalClass</key>
\t<string>NSApplication</string>
</dict>
</plist>
''';

const String debugEntitlements = '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
\t<key>com.apple.security.app-sandbox</key>
\t<true/>
\t<key>com.apple.security.cs.allow-jit</key>
\t<true/>
\t<key>com.apple.security.network.server</key>
\t<true/>
</dict>
</plist>
''';

const String releaseEntitlements = '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
\t<key>com.apple.security.app-sandbox</key>
\t<true/>
</dict>
</plist>
''';

const String pubspecWith = '''name: demo
dependencies:
  flutter:
    sdk: flutter
  logspy: ^1.0.0-beta.1
''';

const String pubspecWithout = '''name: demo
dependencies:
  flutter:
    sdk: flutter
# logspy: ^1.0.0 (only a comment)
''';

const String mainWith = '''import 'package:flutter/material.dart';
import 'package:logspy/logspy.dart';

void main() => LogSpy.run(() => runApp(MaterialApp(
      builder: LogSpy.overlay,
      navigatorObservers: [LogSpy.navigatorObserver],
    )));
''';

/// Starts LOGSPY, with no button and no pages.
const String mainStartOnly = '''import 'package:flutter/material.dart';
import 'package:logspy/logspy.dart';

void main() => LogSpy.run(() => runApp(const Placeholder()));
''';

const String mainWithout = '''import 'package:flutter/material.dart';

void main() => runApp(const Placeholder());
''';

const String lockFile = '''packages:
  args:
    dependency: transitive
    description:
      name: args
      url: "https://pub.dev"
    source: hosted
    version: "2.7.0"
  logspy:
    dependency: "direct main"
    description:
      path: "."
    source: path
    version: "1.0.0-beta.1"
sdks:
  dart: ">=3.6.0 <4.0.0"
''';

/// Creates a temp project shaped like `flutter create` output.
Directory makeProject({
  bool withLogspy = false,
  List<String> platforms = const ['android', 'ios', 'macos', 'web', 'windows', 'linux'],
  bool debugManifests = true,
}) {
  final root = Directory.systemTemp.createTempSync('logspy_cli_');
  void write(String rel, String content) {
    final f = File('${root.path}/$rel');
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(content);
  }

  write('pubspec.yaml', withLogspy ? pubspecWith : pubspecWithout);
  write('lib/main.dart', withLogspy ? mainWith : mainWithout);
  if (platforms.contains('android')) {
    write('android/app/src/main/AndroidManifest.xml', mainManifest);
    if (debugManifests) {
      write('android/app/src/debug/AndroidManifest.xml', variantManifest);
      write('android/app/src/profile/AndroidManifest.xml', variantManifest);
    }
  }
  if (platforms.contains('ios')) write('ios/Runner/Info.plist', iosInfoPlist);
  if (platforms.contains('macos')) {
    write('macos/Runner/Info.plist', macInfoPlist);
    write('macos/Runner/DebugProfile.entitlements', debugEntitlements);
    write('macos/Runner/Release.entitlements', releaseEntitlements);
  }
  for (final p in ['web', 'windows', 'linux']) {
    if (platforms.contains(p)) Directory('${root.path}/$p').createSync();
  }
  return root;
}

/// Reads a project file.
String read(Directory root, String rel) => File('${root.path}/$rel').readAsStringSync();

/// Every file under [root] mapped to its content.
Map<String, String> snapshot(Directory root) => {
      for (final f in root.listSync(recursive: true).whereType<File>())
        f.path: f.readAsStringSync(),
    };
