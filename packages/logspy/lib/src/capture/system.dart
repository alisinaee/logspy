import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../core/version.dart';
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

  /// Reads device_info_plus and package_info_plus. Never throws.
  static Future<SystemSnapshot> collect() async {
    final sections = _baseSections();
    var os = platform.osName;
    var version = platform.osVersion;
    try {
      final info = await PackageInfo.fromPlatform();
      sections['App'] = {
        'Name': info.appName,
        'Package': info.packageName,
        'Version': info.version,
        'Build': info.buildNumber,
        if ((info.installerStore ?? '').isNotEmpty) 'Installer': info.installerStore!,
      };
    } catch (_) {}
    try {
      final device = await DeviceInfoPlugin().deviceInfo;
      final data = device.data;
      final picked = <String, String>{};
      void put(String label, Object? value) {
        if (value == null) return;
        final text = value.toString();
        if (text.isNotEmpty && text != 'null') picked[label] = text;
      }

      if (device is AndroidDeviceInfo) {
        os = 'android';
        version = device.version.release;
        put('Model', '${device.manufacturer} ${device.model}');
        put('Android', '${device.version.release} (API ${device.version.sdkInt})');
        put('Physical device', device.isPhysicalDevice);
        put('Brand', device.brand);
        put('ABIs', device.supportedAbis.join(', '));
      } else if (device is IosDeviceInfo) {
        os = 'ios';
        version = device.systemVersion;
        put('Model', device.utsname.machine);
        put('Name', device.model);
        put('iOS', device.systemVersion);
        put('Physical device', device.isPhysicalDevice);
      } else if (device is MacOsDeviceInfo) {
        os = 'macos';
        version = '${device.majorVersion}.${device.minorVersion}.${device.patchVersion}';
        put('Model', device.model);
        put('macOS', device.osRelease);
        put('Architecture', device.arch);
        put('Memory', '${(device.memorySize / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB');
      } else if (device is WindowsDeviceInfo) {
        os = 'windows';
        version = '${device.majorVersion}.${device.minorVersion}.${device.buildNumber}';
        put('Product', device.productName);
        put('Display version', device.displayVersion);
        put('Computer', device.computerName);
      } else if (device is LinuxDeviceInfo) {
        os = 'linux';
        version = device.versionId ?? version;
        put('Distribution', device.prettyName);
        put('Machine', device.machineId == null ? null : 'set');
      } else if (device is WebBrowserInfo) {
        put('Browser', device.browserName.name);
        put('User agent', device.userAgent);
        put('Language', device.language);
        put('Platform', device.platform);
      } else {
        data.forEach(put);
      }
      sections['Device'] = picked;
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
