import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;

import '../core/config.dart';
import '../core/runtime.dart';
import '../core/version.dart';
import '../format/scrubber.dart';
import '../platform/device_facts.dart';
import '../platform/platform.dart' as platform;

/// Device and app facts, collected at start.
@immutable
class SystemSnapshot {
  /// Creates a snapshot.
  const SystemSnapshot({
    required this.os,
    required this.osVersion,
    required this.sections,
  });

  /// What LOGSPY knows without platform plugins.
  factory SystemSnapshot.fallback() => SystemSnapshot(
        os: platform.osName,
        osVersion: platform.osVersion,
        sections: _baseSections(),
      );

  /// Lower-case OS name.
  final String os;

  /// OS version, digits and dots.
  final String osVersion;

  /// Titled groups of facts, such as App and Device.
  final Map<String, Map<String, String>> sections;

  /// Reads the app's and the device's facts. Never throws.
  static Future<SystemSnapshot> collect() async {
    final sections = _baseSections();
    var os = platform.osName;
    var version = platform.osVersion;
    try {
      sections['App'] = await readAppFacts();
    } catch (_) {}
    try {
      final device = await readDeviceFacts();
      os = device.os ?? os;
      version = device.osVersion ?? version;
      sections['Device'] = device.facts;
    } catch (_) {}
    return SystemSnapshot(
      os: os,
      osVersion: version.replaceAll(RegExp(r'[^\d.]'), ''),
      sections: sections,
    );
  }

  /// This snapshot with everything that can change as it is now: the screen,
  /// its settings, and on the web the address of the page. Android tells the
  /// size of the screen only after the app has started.
  SystemSnapshot refreshed() => SystemSnapshot(
        os: os,
        osVersion: osVersion,
        sections: {...sections, ..._baseSections()},
      );

  // The one of the binding, which a test can change.
  static PlatformDispatcher get _dispatcher {
    try {
      return WidgetsBinding.instance.platformDispatcher;
    } catch (_) {
      return PlatformDispatcher.instance;
    }
  }

  static Map<String, Map<String, String>> _baseSections() {
    final dispatcher = _dispatcher;
    final view = dispatcher.views.firstOrNull;
    return {
      'Runtime': {
        'LOGSPY': logspyVersion,
        'Platform': platform.osName,
        'Build mode': kReleaseMode
            ? 'release'
            : kProfileMode
                ? 'profile'
                : 'debug',
        'Runtime': platform.runtimeDescription,
        if (platform.isWeb)
          'Page': (LogSpyRuntime.instance?.scrubber ?? LogSpyScrubber(const LogSpyCapture()))
              .text(platform.pageUrl),
      },
      'Screen': {
        if (view != null && !view.physicalSize.isEmpty) ...{
          'Size': '${(view.physicalSize.width / view.devicePixelRatio).round()} × '
              '${(view.physicalSize.height / view.devicePixelRatio).round()} dp',
          'Pixel ratio': view.devicePixelRatio.toStringAsFixed(2),
        },
        'Locale': dispatcher.locale.toLanguageTag(),
        'Brightness': dispatcher.platformBrightness.name,
        'Text scale': dispatcher.textScaleFactor.toStringAsFixed(2),
      },
    };
  }

  /// The panel's system message. `system.ua` keeps the upstream panel
  /// working; `system.details` is what the LOGSPY panel shows.
  Map<String, Object?> toWire(String deviceName) => {
        'system': {
          'ua': deviceName,
          'platform': os,
          'details': sections,
        },
        'features': <String, Object?>{},
      };
}
