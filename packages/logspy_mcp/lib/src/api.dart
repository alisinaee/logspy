import 'dart:convert';

import 'package:http/http.dart' as http;

final _credential = RegExp(
  r'''((?:secret|password|token)=|Bearer )[^&#\s'"]+''',
  caseSensitive: false,
);
final _userInfo = RegExp(r'(://)[^/?#\s]+@');

/// Hides room secrets, passwords and tokens in text that leaves the process.
String redact(String text) => text
    .replaceAllMapped(_credential, (m) => '${m[1]}***')
    .replaceAllMapped(_userInfo, (m) => '${m[1]}***@');

/// A failure with a message that is safe to show to an agent.
class LogspyException implements Exception {
  LogspyException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// HTTP client for the LOGSPY server (room list, recordings, login).
class LogspyApi {
  LogspyApi({
    required String server,
    this.ssl = false,
    this.password,
    http.Client? client,
  }) : _client = client ?? http.Client(),
       base = Uri.parse(
         server.contains('://')
             ? server
             : '${ssl ? 'https' : 'http'}://$server',
       );

  final bool ssl;
  final String? password;
  final Uri base;
  final http.Client _client;
  String? _token;

  bool get _secure => base.scheme == 'https' || base.scheme == 'wss' || ssl;

  Uri uri(String path, [Map<String, Object?>? query]) {
    final prefix =
        base.path.endsWith('/')
            ? base.path.substring(0, base.path.length - 1)
            : base.path;
    final q = <String, String>{
      for (final e in (query ?? const {}).entries)
        if (e.value != null) e.key: '${e.value}',
    };
    return Uri(
      scheme: _secure ? 'https' : 'http',
      host: base.host,
      port: base.hasPort ? base.port : null,
      path: '$prefix/api/v1$path',
      queryParameters: q.isEmpty ? null : q,
    );
  }

  /// WebSocket URL for joining [address] as the debugger.
  Uri socketUri(String address, String secret) => Uri(
    scheme: _secure ? 'wss' : 'ws',
    host: base.host,
    port: base.hasPort ? base.port : null,
    path: '${base.path.replaceAll(RegExp(r'/$'), '')}/api/v1/ws/room/join',
    queryParameters: {
      'address': address,
      'name': 'logspy_mcp',
      'userId': 'Debugger',
      'secret': secret,
    },
  );

  Map<String, String> get _headers => {
    if (_token != null) 'Authorization': 'Bearer $_token',
  };

  /// Token for the WebSocket, or null when no password is configured.
  Future<Map<String, String>> socketHeaders() async {
    if (_token == null && password != null) {
      try {
        await _login();
      } catch (_) {
        // The socket attempt will report the real failure.
      }
    }
    return _headers;
  }

  Future<void> _login() async {
    final res = await _client.post(
      uri('/auth/verify'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'password': password}),
    );
    Object? body;
    try {
      body = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {}
    final data = body is Map ? body['data'] : null;
    if (res.statusCode == 200 && data is Map && data['token'] is String) {
      _token = data['token'] as String;
      return;
    }
    final msg = body is Map ? body['message'] : null;
    throw LogspyException(
      'Login failed: password was rejected'
      '${msg is String && msg.isNotEmpty ? ' ($msg)' : ''}.',
    );
  }

  Future<http.Response> _get(Uri url) async {
    http.Response res;
    try {
      res = await _client.get(url, headers: _headers);
      if (res.statusCode == 401) {
        if (password == null) {
          throw LogspyException(
            'The server requires a password. Start '
            'logspy_mcp with --password or set LOGSPY_PASSWORD.',
          );
        }
        await _login();
        res = await _client.get(url, headers: _headers);
      }
    } on LogspyException {
      rethrow;
    } catch (e) {
      throw LogspyException(
        'Cannot reach the LOGSPY server at '
        '${base.host}${base.hasPort ? ':${base.port}' : ''}: ${redact('$e')}',
      );
    }
    if (res.statusCode == 401) {
      throw LogspyException('The server rejected the credentials (401).');
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw LogspyException(
        'Server answered HTTP ${res.statusCode} for '
        '${url.path}.',
      );
    }
    return res;
  }

  Object? _decode(http.Response res) {
    try {
      return jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      throw LogspyException('Server sent a response that is not JSON.');
    }
  }

  /// Unwraps `{success, data, message}`.
  Object? _data(Object? body) {
    if (body is Map && body.containsKey('success')) {
      if (body['success'] != true) {
        throw LogspyException('Server error: ${body['message']}');
      }
      return body['data'];
    }
    return body;
  }

  /// `GET /room/list`.
  Future<List<Map<String, Object?>>> listRooms({String? project}) async {
    final res = await _get(
      uri('/room/list', {
        if (project != null && project.trim().isNotEmpty)
          'group': project.trim(),
      }),
    );
    final data = _data(_decode(res));
    return [
      if (data is List)
        for (final r in data)
          if (r is Map) r.cast<String, Object?>(),
    ];
  }

  /// `GET /log/list`.
  Future<List<Map<String, Object?>>> listRecordings({int size = 20}) async {
    final res = await _get(uri('/log/list', {'page': 1, 'size': size}));
    final data = _data(_decode(res));
    final items = data is Map ? data['data'] : null;
    return [
      if (items is List)
        for (final r in items)
          if (r is Map) r.cast<String, Object?>(),
    ];
  }

  /// `GET /log/download`. Returns the decoded JSON file.
  Future<Object?> downloadRecording(String fileId) async {
    final res = await _get(uri('/log/download', {'fileId': fileId}));
    final body = _decode(res);
    if (body is Map && body.containsKey('success')) return _data(body);
    return body;
  }

  void close() => _client.close();
}
