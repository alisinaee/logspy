import 'dart:convert';

import 'package:http/http.dart' as http;

import 'issues.dart';
import 'text.dart';

final _credential = RegExp(
  r'''((?:secret|password|passwd|pwd|token|api_?key|authorization|cookie)=|(?:Bearer|Basic) )[^&#\s'"`]+''',
  caseSensitive: false,
);
final _jwt = RegExp(
  r'\beyJ[A-Za-z0-9_-]{8,}\.eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b',
);
final _secretHeader = RegExp(
  r'(^|[\r\n])((?:authorization|proxy-authorization|cookie|set-cookie|x-api-key|x-auth-token|x-access-token|x-csrf-token|x-xsrf-token)\s*:\s*)(?!<redacted>|(?:Bearer|Basic)\s)([^\r\n]+)',
  caseSensitive: false,
);
// The same headers inside a cURL command, up to the closing quote.
final _curlSecretHeader = RegExp(
  r"(-H ')((?:authorization|proxy-authorization|cookie|set-cookie|x-api-key|x-auth-token|x-access-token|x-csrf-token|x-xsrf-token)\s*:(?!\s*(?:<redacted>|(?:Bearer|Basic) \*\*\*)')\s*)(?:[^']|'\\'')*'",
  caseSensitive: false,
);
final _userInfo = RegExp(r'(://)[^/?#\s]+@');

/// Hides room secrets, passwords and tokens in text that leaves the process.
String redact(String text) => text
    .replaceAllMapped(_credential, (m) => '${m[1]}***')
    .replaceAll(_jwt, '***')
    .replaceAllMapped(_secretHeader, (m) => '${m[1]}${m[2]}***')
    .replaceAllMapped(_curlSecretHeader, (m) => "${m[1]}${m[2]}***'")
    .replaceAllMapped(_userInfo, (m) => '${m[1]}***@');

/// A failure with a message that is safe to show to an agent.
class LogspyException implements Exception {
  /// Creates the failure.
  LogspyException(this.message);

  /// What went wrong, without secrets.
  final String message;
  @override
  String toString() => message;
}

/// Something the caller named does not exist, or the name is ambiguous.
class LogspyNotFoundException extends LogspyException {
  /// Creates the failure. [candidates] lists what matched, one per line.
  LogspyNotFoundException(this.summary, [this.candidates = ''])
    : super(candidates.isEmpty ? summary : '$summary\n$candidates');

  /// The message without the candidates.
  final String summary;

  /// Text that came from devices.
  final String candidates;
}

/// The device or server did not answer in time.
class LogspyTimeoutException extends LogspyException {
  /// Creates the failure.
  LogspyTimeoutException(super.message);
}

/// HTTP client for the LOGSPY server (room list, recordings, login).
class LogspyApi {
  LogspyApi({
    required String server,
    this.ssl = false,
    this.password,
    this.onPasswordNeeded,
    http.Client? client,
  }) : _client = client ?? http.Client(),
       base = Uri.parse(
         server.contains('://')
             ? server
             : '${ssl ? 'https' : 'http'}://$server',
       );

  final bool ssl;
  String? password;

  /// Asked once when the server wants a password and none is set.
  final Future<String?> Function()? onPasswordNeeded;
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

  Future<http.Response> _send(String method, Uri url, {Object? body}) async {
    Future<http.Response> dispatch() {
      final headers = {
        ..._headers,
        if (body != null) 'Content-Type': 'application/json',
      };
      final encoded = body == null ? null : jsonEncode(body);
      return switch (method) {
        'GET' => _client.get(url, headers: headers),
        'PUT' => _client.put(url, headers: headers, body: encoded),
        'POST' => _client.post(url, headers: headers, body: encoded),
        _ => throw ArgumentError('Unsupported HTTP method: $method'),
      };
    }

    http.Response res;
    try {
      res = await dispatch();
      if (res.statusCode == 401) {
        password ??= await onPasswordNeeded?.call();
        if (password == null || password!.isEmpty) {
          password = null;
          throw LogspyException(
            'The server requires a password. Set LOGSPY_PASSWORD '
            '(logspy_mcp also takes --password).',
          );
        }
        await _login();
        res = await dispatch();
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
      String? code;
      String? message;
      try {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map) {
          if (decoded['code'] is String &&
              (decoded['code'] as String).isNotEmpty) {
            code = decoded['code'] as String;
          }
          if (decoded['message'] is String &&
              (decoded['message'] as String).isNotEmpty) {
            message = decoded['message'] as String;
          }
        }
      } catch (_) {}
      final codePart = code == null ? '' : ' ($code)';
      final msgPart = message == null ? '.' : ': ${redact(message)}';
      throw LogspyException(
        'Server answered HTTP ${res.statusCode}$codePart for '
        '${url.path}$msgPart',
      );
    }
    return res;
  }

  Future<http.Response> _get(Uri url) => _send('GET', url);

  Future<http.Response> _put(Uri url, Object? body) =>
      _send('PUT', url, body: body);

  Future<http.Response> _post(Uri url, Object? body) =>
      _send('POST', url, body: body);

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
    final http.Response res;
    try {
      res = await _get(uri('/log/download', {'fileId': fileId}));
    } on LogspyException catch (e) {
      // The server answers 400 for an id it cannot find.
      if (!e.message.contains(RegExp('HTTP 40[04]'))) rethrow;
      throw LogspyNotFoundException(
        'No recording with fileId "$fileId". List the recordings for ids.',
      );
    }
    final body = _decode(res);
    if (body is Map && body.containsKey('success')) return _data(body);
    return body;
  }

  /// `GET /settings`. Readable without a password so devices can fetch it.
  Future<Map<String, Object?>> getSettings({String? project}) async {
    final p = project?.trim();
    final res = await _get(
      uri('/settings', {if (p != null && p.isNotEmpty) 'project': p}),
    );
    final data = _data(_decode(res));
    if (data is Map) return data.cast<String, Object?>();
    throw LogspyException('Server sent unexpected settings data.');
  }

  /// `PUT /settings`. Requires a configured panel password and Bearer token.
  Future<Map<String, Object?>> saveSettings({
    required int version,
    required Map<String, Object?> settings,
    Map<String, Object?>? projects,
    String? note,
  }) async {
    final res = await _put(uri('/settings'), {
      'version': version,
      'note': note?.trim() ?? '',
      'settings': settings,
      'projects': projects ?? const <String, Object?>{},
    });
    final data = _data(_decode(res));
    if (data is Map) return data.cast<String, Object?>();
    throw LogspyException('Server sent unexpected settings data.');
  }

  /// `GET /settings/history`. Requires a Bearer token when password-protected.
  Future<List<Map<String, Object?>>> getSettingsHistory() async {
    final res = await _get(uri('/settings/history'));
    final data = _data(_decode(res));
    return [
      if (data is List)
        for (final item in data)
          if (item is Map) item.cast<String, Object?>(),
    ];
  }

  /// `POST /settings/rollback`. Requires a configured panel password and token.
  Future<Map<String, Object?>> rollbackSettings({
    required int version,
    required int targetVersion,
    String? note,
  }) async {
    final res = await _post(uri('/settings/rollback'), {
      'version': version,
      'targetVersion': targetVersion,
      'note': note?.trim() ?? '',
    });
    final data = _data(_decode(res));
    if (data is Map) return data.cast<String, Object?>();
    throw LogspyException('Server sent unexpected settings data.');
  }

  /// A call to `/reports`, which servers up to 1.2.0 do not have.
  Future<Map<String, Object?>> _reports(
    String method,
    Uri url, {
    Object? body,
    String? id,
  }) async {
    Object? decoded;
    try {
      final res = await _send(method, url, body: body);
      // A server without the route may answer with the web page instead.
      try {
        decoded = jsonDecode(utf8.decode(res.bodyBytes));
      } catch (_) {
        throw LogspyException(oldServerForIssues);
      }
    } on LogspyException catch (e) {
      if (e.message.contains('ISSUE_NOT_FOUND')) {
        throw LogspyNotFoundException(
          id == null
              ? 'No such issue. List the issues for ids.'
              : 'No issue with id "${oneLine(id)}". List the issues for ids.',
        );
      }
      if (e.message.contains(RegExp('HTTP 40[45] '))) {
        throw LogspyException(oldServerForIssues);
      }
      rethrow;
    }
    final data = _data(decoded);
    if (data is Map) return data.cast<String, Object?>();
    throw LogspyException(oldServerForIssues);
  }

  /// `GET /reports/issues`.
  Future<Map<String, Object?>> listIssues(Map<String, Object?> query) =>
      _reports('GET', uri('/reports/issues', query));

  /// `GET /reports/issues/:id`.
  Future<Map<String, Object?>> getIssue(String id, {String? range}) {
    // The id is one path segment, not a path.
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
      throw LogspyNotFoundException(
        'No issue with id "${oneLine(id)}". List the issues for ids.',
      );
    }
    return _reports(
      'GET',
      uri('/reports/issues/$id', {'range': range}),
      id: id,
    );
  }

  /// `POST /reports/issues/status`.
  Future<Map<String, Object?>> setIssueStatus(
    List<String> ids,
    String status,
  ) => _reports(
    'POST',
    uri('/reports/issues/status'),
    body: {'ids': ids, 'status': status},
  );

  void close() => _client.close();
}
