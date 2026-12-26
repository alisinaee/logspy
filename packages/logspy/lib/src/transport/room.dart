import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/ids.dart';

/// A room on the server. The device creates one and joins it; the panel
/// lists rooms by project.
class LogSpyRoom {
  /// Creates a room description.
  const LogSpyRoom({required this.address, required this.name});

  /// The room id used to join.
  final String address;

  /// The device name stored on the server.
  final String name;
}

/// Builds the http and WebSocket addresses for a server.
class LogSpyEndpoints {
  /// Creates endpoints for `host[:port][/path]` [server].
  LogSpyEndpoints(String server, {required this.ssl})
      : server = server
            .trim()
            .replaceFirst(RegExp(r'^[a-z]+://', caseSensitive: false), '')
            .replaceFirst(RegExp(r'/+$'), '');

  /// Whether [server] is written with `https://` or `wss://`, which asks for
  /// TLS when the config does not say.
  static bool hasTlsScheme(String server) =>
      RegExp(r'^(https|wss)://', caseSensitive: false).hasMatch(server.trim());

  /// `host[:port][/path]` with any scheme and trailing slash removed.
  final String server;

  /// Whether there is a server at all. Without one LOGSPY sends nothing.
  bool get hasServer => server.isNotEmpty;

  /// Use https/wss.
  final bool ssl;

  /// `http://host:port` or `https://host:port`.
  String get httpBase => '${ssl ? 'https' : 'http'}://$server';

  /// `ws://host:port` or `wss://host:port`.
  String get wsBase => '${ssl ? 'wss' : 'ws'}://$server';

  /// `POST /api/v1/room/create`.
  Uri createRoom({
    required String name,
    required String project,
    required String title,
  }) =>
      Uri.parse('$httpBase/api/v1/room/create').replace(
        queryParameters: {'name': name, 'group': project, 'title': title},
      );

  /// The WebSocket URL that joins [address] as the device.
  Uri joinRoom(String address, {String? secret}) =>
      Uri.parse('$wsBase/api/v1/ws/room/join').replace(queryParameters: {
        'address': address,
        'name': 'client:${randomId()}',
        'userId': 'Client',
        'forceCreate': 'true',
        'useSecret': '${secret != null && secret.isNotEmpty}',
        'secret': secret ?? '',
      });

  /// `GET /api/v1/privacy-policy`.
  Uri get privacyPolicy => Uri.parse('$httpBase/api/v1/privacy-policy');

  /// `GET /api/v1/settings` (optionally scoped to [project]).
  Uri settings({String? project}) {
    final uri = Uri.parse('$httpBase/api/v1/settings');
    final trimmed = project?.trim() ?? '';
    if (trimmed.isEmpty) return uri;
    return uri.replace(queryParameters: {'project': trimmed});
  }

  /// `POST /api/v1/reports/events`.
  Uri get reports => Uri.parse('$httpBase/api/v1/reports/events');

  /// `POST /api/v1/log/upload`.
  Uri uploadLog(Map<String, String> query) =>
      Uri.parse('$httpBase/api/v1/log/upload').replace(queryParameters: query);

  /// The panel page for one device. The panel routes by hash.
  ///
  /// A device with a secret ([locked]) is opened from the device list, which
  /// asks for the secret. The secret is never part of the link.
  String debugLink({required String address, required String project, bool locked = false}) {
    if (locked) return '$httpBase/#/room-list';
    return '$httpBase/#/devtools?address=${Uri.encodeQueryComponent(address)}'
        '&group=${Uri.encodeQueryComponent(project)}';
  }

  /// Whether [url] points at this server, so LOGSPY never records its own
  /// traffic.
  bool owns(Uri url) {
    final base = Uri.tryParse(httpBase);
    if (base == null || base.host.isEmpty) return false;
    if (url.host.toLowerCase() != base.host.toLowerCase()) return false;
    if (_portOf(url) != base.port) return false;
    final prefix = base.path.replaceFirst(RegExp(r'/+$'), '');
    return prefix.isEmpty || url.path == prefix || url.path.startsWith('$prefix/');
  }

  // Dart gives 0 for a ws or wss address without a port.
  static int _portOf(Uri url) {
    if (url.port != 0) return url.port;
    return url.isScheme('https') || url.isScheme('wss') ? 443 : 80;
  }
}

/// Creates a room. Throws on any failure; the caller retries.
Future<LogSpyRoom> createRoom(
  http.Client client,
  LogSpyEndpoints endpoints, {
  required String name,
  required String project,
  required String title,
  String? secret,
}) async {
  final response = await client
      .post(
        endpoints.createRoom(name: name, project: project, title: title),
        body: jsonEncode({
          'useSecret': secret != null && secret.isNotEmpty,
          'secret': secret ?? '',
        }),
      )
      .timeout(const Duration(seconds: 10));
  if (response.statusCode < 200 || response.statusCode >= 300) {
    throw StateError('Room create failed: HTTP ${response.statusCode}');
  }
  final body = jsonDecode(response.body);
  final data = body is Map ? body['data'] : null;
  final address = data is Map ? data['address'] : null;
  if (address is! String || address.isEmpty) {
    throw const FormatException('Room create returned no address');
  }
  return LogSpyRoom(address: address, name: (data as Map)['name'] as String? ?? name);
}
