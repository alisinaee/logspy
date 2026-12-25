import 'dart:convert';

import 'api.dart';
import 'text.dart';

/// Operating system from a room name or browser user agent.
String osOf(String name) {
  final lower = name.toLowerCase();
  final m = RegExp(
    r'^(android|ios|ipados|macos|windows|linux|web)/([\w.\-]+)',
  ).firstMatch(lower);
  if (m != null) return '${m.group(1)} ${m.group(2)}';
  if (lower.contains('iphone') || lower.contains('ipad')) return 'ios';
  if (lower.contains('android')) return 'android';
  if (lower.contains('mac os') || lower.contains('macintosh')) return 'macos';
  if (lower.contains('windows')) return 'windows';
  if (lower.contains('linux')) return 'linux';
  return 'unknown';
}

/// The LOGSPY SDK identifier and version in a room name, or `browser`.
String sdkOf(String name) {
  final m = RegExp(
    r'(logspy(?:-[a-z0-9]+)?)/([\w.\-+]+)',
  ).firstMatch(name.toLowerCase());
  return m != null ? '${m.group(1)} ${m.group(2)}' : 'browser';
}

/// Whether a device can be told what to do.
enum RemoteControl {
  /// It answers `/tracking`, `/record` and `/run`.
  on,

  /// The app passed `remoteControl: false` to LOGSPY.
  off,

  /// The SDK is older than 1.1, or not LOGSPY.
  unsupported,
}

/// What a device answers when its app turned remote control off.
const remoteControlOffMessage = 'This app has turned remote control off.';

/// What we say about an SDK that cannot be controlled.
const oldSdkMessage =
    'This device runs a LOGSPY version without remote control. '
    'Update the logspy package in the app.';

/// A device (room) as the server lists it, with its tags parsed.
class LogspyDevice {
  /// Creates a device. Normally built by [LogspyDevice.fromRoom].
  LogspyDevice({
    required this.address,
    this.project = '',
    this.title = '',
    this.name = '',
    this.os = 'unknown',
    this.sdk = 'browser',
    this.connected = false,
    this.watched = false,
    this.lastActive,
    this.tracking,
    this.recordingSince,
    this.user,
    this.traits = const {},
    this.actions = const [],
    this.hasSecret = false,
  });

  /// Parses one entry of the room list. The room secret is not kept.
  factory LogspyDevice.fromRoom(Map<String, Object?> room) {
    final tags = room['tags'] is Map ? room['tags'] as Map : const {};
    String? tag(String key) {
      final v = tags[key];
      return v is String && v.isNotEmpty ? v : null;
    }

    Object? decode(String key) {
      final v = tag(key);
      if (v == null) return null;
      try {
        return jsonDecode(v);
      } on FormatException {
        return null;
      }
    }

    final traits = decode('traits');
    final actions = decode('actions');
    final roomName = '${room['name'] ?? ''}';
    final device = tag('name') ?? roomName;
    final conns = room['connections'];
    bool has(String id) =>
        conns is List && conns.any((c) => c is Map && c['userId'] == id);
    final since = int.tryParse(tag('recording') ?? '');
    final tracking = tag('tracking');
    return LogspyDevice(
      address: '${room['address'] ?? ''}',
      project: '${room['group'] ?? tags['group'] ?? ''}',
      title: tag('title') ?? '',
      name: device,
      os: osOf(roomName.isEmpty ? device : roomName),
      sdk: sdkOf('$roomName $device'),
      connected: has('Client'),
      watched: has('Debugger'),
      lastActive: room['activeAt'] as String?,
      tracking: tracking == null ? null : tracking == 'on',
      recordingSince:
          since == null || since.abs() > 8640000000000000
              ? null
              : DateTime.fromMillisecondsSinceEpoch(since, isUtc: true),
      user: tag('user'),
      traits:
          traits is Map
              ? {for (final e in traits.entries) '${e.key}': '${e.value}'}
              : const {},
      actions: actions is List ? [for (final a in actions) '$a'] : const [],
      hasSecret: room['useSecret'] == true,
    );
  }

  /// Room address: the id the server knows the device by.
  final String address;

  /// Project (room group).
  final String project;

  /// Page or app title.
  final String title;

  /// Device name, for example `android/14 logspy/1.0.0`.
  final String name;

  /// Operating system and version.
  final String os;

  /// SDK name and version.
  final String sdk;

  /// True while the app is connected.
  final bool connected;

  /// True while a panel or another debugger is connected.
  final bool watched;

  /// When the server last saw the room.
  final String? lastActive;

  /// Capture on or off. Null for an SDK too old to be controlled.
  final bool? tracking;

  /// When the running recording started, or null.
  final DateTime? recordingSince;

  /// The id the app passed to `LogSpy.identify`.
  final String? user;

  /// Extra facts about the user.
  final Map<String, String> traits;

  /// Actions the app registered.
  final List<String> actions;

  /// True when joining needs the room secret.
  final bool hasSecret;

  /// Whether the device can be controlled. Such an app publishes its tracking
  /// state; one that does not is either locked or too old, told apart by the
  /// SDK version in its name.
  RemoteControl get remoteControl {
    if (tracking != null) return RemoteControl.on;
    if (sdk.startsWith('logspy-')) return RemoteControl.off;
    final v = RegExp(r'^logspy (\d+)\.(\d+)').firstMatch(sdk);
    if (v == null) return RemoteControl.unsupported;
    final major = int.parse(v[1]!);
    return major > 1 || (major == 1 && int.parse(v[2]!) >= 1)
        ? RemoteControl.off
        : RemoteControl.unsupported;
  }

  /// Whether commands that change the app can work.
  bool get controllable => remoteControl == RemoteControl.on;

  /// Tracking as people read it: `on`, `off`, or why it is unknown.
  String get trackingLabel => switch (remoteControl) {
    RemoteControl.on => tracking! ? 'on' : 'off',
    RemoteControl.off => 'unknown (the app turned remote control off)',
    RemoteControl.unsupported => 'unsupported (older SDK)',
  };

  /// A short line naming the device, safe to print.
  String get label =>
      oneLine('${title.isEmpty ? name : title} ($address)').trim();

  /// Stable JSON form. Never holds the room secret.
  Map<String, Object?> toJson() => {
    'address': address,
    'project': project,
    'title': title,
    'name': name,
    'os': os,
    'sdk': sdk,
    'connected': connected,
    'watched': watched,
    'lastActive': lastActive,
    'tracking': tracking == null ? null : (tracking! ? 'on' : 'off'),
    'remoteControl': remoteControl.name,
    'recordingSince': recordingSince?.toIso8601String(),
    'user': user,
    'traits': traits,
    'actions': actions,
    'secret': hasSecret,
  };
}

/// Picks the device [query] names: a full address, an address prefix, a user id
/// or a title. When several match and only one is connected, that one wins.
/// Throws [LogspyNotFoundException] with the candidates otherwise.
LogspyDevice matchDevice(List<LogspyDevice> devices, String query) {
  final wanted = query.trim();
  if (wanted.isEmpty) throw LogspyException('A device is required.');
  var address = wanted.split('#').first;
  try {
    address = Uri.decodeComponent(address);
  } on ArgumentError {
    // Not percent-encoded; keep it as typed.
  }
  for (final d in devices) {
    if (d.address == address) return d;
  }
  final lower = wanted.toLowerCase();
  var hits = [
    for (final d in devices)
      if ((address.isNotEmpty && d.address.startsWith(address)) ||
          d.user == wanted ||
          d.title.toLowerCase() == lower)
        d,
  ];
  if (hits.length > 1) {
    final online = [
      for (final d in hits)
        if (d.connected) d,
    ];
    if (online.length == 1) hits = online;
  }
  if (hits.length == 1) return hits.first;
  if (hits.isEmpty) {
    throw LogspyNotFoundException(
      'No device matches "${oneLine(wanted)}". The room may have closed. '
      'List the devices for current addresses (list_devices, or '
      '`logspy devices`).',
    );
  }
  final list = [
    for (final d in hits)
      '  ${d.address}  ${oneLine(d.title)}'
          '${d.user == null ? '' : '  user ${oneLine(d.user!)}'}'
          '  ${d.connected ? 'online' : 'offline'}',
  ];
  throw LogspyNotFoundException(
    '"${oneLine(wanted)}" matches ${hits.length} devices. Use an address:',
    list.join('\n'),
  );
}
