// Documented in device_facts_stub.dart.
// ignore_for_file: public_member_api_docs
import 'package:device_info_plus/device_info_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'device_facts_stub.dart' show DeviceFacts;

export 'device_facts_stub.dart' show DeviceFacts;

Future<Map<String, String>> readAppFacts() async {
  final info = await PackageInfo.fromPlatform();
  return {
    'Name': info.appName,
    'Package': info.packageName,
    'Version': info.version,
    'Build': info.buildNumber,
    if ((info.installerStore ?? '').isNotEmpty) 'Installer': info.installerStore!,
  };
}

Future<DeviceFacts> readDeviceFacts() async {
  final device = await DeviceInfoPlugin().deviceInfo;
  String? os;
  String? version;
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
    version = device.versionId;
    put('Distribution', device.prettyName);
    put('Machine', device.machineId == null ? null : 'set');
  } else {
    device.data.forEach(put);
  }
  return (os: os, osVersion: version, facts: picked);
}
