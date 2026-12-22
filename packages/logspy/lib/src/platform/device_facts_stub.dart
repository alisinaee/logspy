/// The OS name and version, when known better than from `platform.dart`, and
/// labelled facts about the device.
typedef DeviceFacts = ({String? os, String? osVersion, Map<String, String> facts});

/// Labelled facts about the app. Throws when they can't be read.
Future<Map<String, String>> readAppFacts() async => const {};

/// Facts about the device. Throws when they can't be read.
Future<DeviceFacts> readDeviceFacts() async =>
    (os: null, osVersion: null, facts: const <String, String>{});
