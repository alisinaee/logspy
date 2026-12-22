import 'package:flutter/foundation.dart';

import '../core/version.dart';
import '../platform/device_facts.dart';
import '../platform/platform.dart' as platform;

/// Device and app facts, collected once at start.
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

  static Map<String, Map<String, String>> _baseSections() {
    final view = PlatformDispatcher.instance.views.firstOrNull;
    final locale = PlatformDispatcher.instance.locale;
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
        if (platform.isWeb) 'Page': platform.pageUrl,
      },
      'Screen': {
        if (view != null) ...{
          'Size': '${(view.physicalSize.width / view.devicePixelRatio).round()} × '
              '${(view.physicalSize.height / view.devicePixelRatio).round()} dp',
          'Pixel ratio': view.devicePixelRatio.toStringAsFixed(2),
        },
        'Locale': locale.toLanguageTag(),
        'Brightness': PlatformDispatcher.instance.platformBrightness.name,
        'Text scale': PlatformDispatcher.instance.textScaleFactor.toStringAsFixed(2),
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
