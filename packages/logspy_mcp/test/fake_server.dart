import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A tiny LOGSPY server stand-in: room list, debugger WebSocket, recordings.
class FakeServer {
  FakeServer._(this._http, {this.password});

  final HttpServer _http;
  final String? password;
  static const token = 'tok-123';

  /// Frames the debugger sent over the socket (decoded).
  final List<Map<String, Object?>> received = [];
  final List<String> requestLog = [];
  final List<WebSocket> sockets = [];
  bool deviceOnline = true;

  /// The room secret, as returned by the room list.
  String secret = 'sec';

  /// Refuse the WebSocket upgrade.
  bool refuseJoin = false;

  /// Upgrade, then answer with an `error` frame instead of `connect`.
  bool rejectJoin = false;

  /// Wait this long before the device answers.
  Duration replyDelay = Duration.zero;

  /// Extra frames the device sends.
  List<Map<String, Object?>> extra = [];
  String? lastSocketAuth;
  String? lastSocketQuery;

  int get port => _http.port;
  String get server => 'localhost:$port';

  static Future<FakeServer> start({String? password}) async {
    final http = await HttpServer.bind('localhost', 0);
    final s = FakeServer._(http, password: password);
    http.listen(s._handle);
    return s;
  }

  Future<void> stop() async {
    for (final s in sockets) {
      await s.close();
    }
    await _http.close(force: true);
  }

  static int t0 = DateTime.utc(2026, 12, 14, 6, 0, 0).millisecondsSinceEpoch;

  Map<String, Object?> room() => {
    'address': 'room-abc123',
    'group': 'shop',
    'name': 'android/14 logspy/1.0.0-beta.1',
    'password': secret,
    'useSecret': true,
    'activeAt': '2026-12-14T06:00:00Z',
    'tags': {'title': 'Home page', 'name': 'Pixel 8', 'group': 'shop'},
    'connections': [
      if (deviceOnline) {'userId': 'Client', 'address': 'dev1', 'name': 'c'},
      {'userId': 'Debugger', 'address': 'dbg0', 'name': 'panel'},
    ],
  };

  static Map<String, Object?> frame(String type, Map<String, Object?> data) => {
    'role': 'client',
    'type': type,
    'data': data,
  };

  static Map<String, Object?> consoleMsg(
    String id,
    String level,
    List<Map<String, Object?>> logs, {
    int offset = 0,
  }) => frame('console', {
    'id': id,
    'logType': level,
    'logs': logs,
    'time': t0 + offset,
    'url': '/home',
  });

  static Map<String, Object?> atom(String text) => {
    'type': 'string',
    'value': text,
  };

  List<Map<String, Object?>> device() => [
    consoleMsg('c1', 'log', [
      atom('hello'),
      {'type': 'number', 'value': 42},
    ]),
    consoleMsg('c2', 'error', [
      atom('boom'),
      {
        'type': 'error',
        'value': {
          'name': 'TypeError',
          'message': 'x is null',
          'stack': 'TypeError: x is null\n    at main (app.dart:1)',
        },
      },
    ], offset: 1000),
    consoleMsg('c3', 'warn', [
      {'type': 'atom', 'value': 'Object {a: 1}'},
    ], offset: 2000),
    consoleMsg('c4', 'log', [
      atom(
        '[ROUTE]\u001fpush\u001fpage\u001fHome\u001f/home\u001fhttp://x/j.json\u001f${t0 + 3000}',
      ),
    ], offset: 3000),
    frame('network', {
      'id': 'n1',
      'method': 'GET',
      'url': 'https://api.test/items?page=1',
      'readyState': 1,
      'startTime': t0 + 100,
    }),
    frame('network', {
      'id': 'n1',
      'method': 'GET',
      'url': 'https://api.test/items?page=1',
      'readyState': 4,
      'status': 500,
      'statusText': 'Server Error',
      'startTime': t0 + 100,
      'endTime': t0 + 350,
      'costTime': 250,
      'requestHeader': [
        ['Accept', 'application/json'],
      ],
      'responseHeader': [
        ['Content-Type', 'application/json'],
      ],
      'response': '{"error":"db down"}',
    }),
    frame('network', {
      'id': 'n2',
      'method': 'POST',
      'url': 'https://api.test/login',
      'readyState': 4,
      'status': 200,
      'startTime': t0 + 200,
      'costTime': 80,
      'requestHeader': [
        ['Content-Type', 'application/json'],
      ],
      'postData': {'user': "o'neil"},
      'response': 'x' * 30000,
    }),
    frame('system', {
      'id': 's1',
      'device': {'model': 'Pixel 8'},
      'os': 'android 14',
    }),
    frame('storage', {
      'id': 'st1',
      'type': 'AppStorage',
      'action': 'get',
      'data': [
        {'name': 'theme', 'value': 'dark'},
      ],
    }),
  ];

  /// Pushes a broadcast frame to every debugger socket.
  void broadcast(Map<String, Object?> msg) {
    for (final s in sockets) {
      s.add(
        jsonEncode({
          'type': 'broadcast',
          'content': {'data': msg},
        }),
      );
    }
  }

  Map<String, Object?> recording() {
    Object? packed(Map<String, Object?> data) =>
        latin1.decode(zlib.encode(utf8.encode(jsonEncode(data))));
    return {
      'list': [
        {
          'type': 'console',
          'timestamp': t0,
          'data': packed({
            'id': 'r1',
            'logType': 'error',
            'logs': [atom('compressed failure')],
            'time': t0,
          }),
        },
        {
          'type': 'console',
          'timestamp': t0 + 500,
          'data': {
            'id': 'r2',
            'logType': 'info',
            'logs': [atom('plain line')],
            'time': t0 + 500,
          },
        },
        {
          'type': 'network',
          'timestamp': t0 + 600,
          'data': packed({
            'id': 'rn1',
            'method': 'GET',
            'url': 'https://api.test/rec',
            'readyState': 4,
            'status': 404,
            'startTime': t0 + 600,
            'costTime': 12,
          }),
        },
        {
          'type': 'meta',
          'timestamp': t0 + 900,
          'data': {
            'title': 'Checkout bug',
            'remark': 'repro steps',
            'startTime': t0,
            'endTime': t0 + 900,
          },
        },
      ],
    };
  }

  Future<void> _handle(HttpRequest req) async {
    final path = req.uri.path;
    requestLog.add('${req.method} $path');
    final auth = req.headers.value('authorization');
    if (path == '/api/v1/auth/verify') {
      final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
      if (password != null && body['password'] == password) {
        return _json(req, {
          'success': true,
          'data': {'token': token, 'expiresIn': 60},
        });
      }
      return _json(req, {
        'success': false,
        'code': 'INVALID_PASSWORD',
        'message': 'bad password',
      });
    }
    if (password != null && auth != 'Bearer $token') {
      req.response.statusCode = 401;
      return _json(req, {'success': false, 'message': 'unauthorized'});
    }
    if (path == '/api/v1/room/list') {
      final g = req.uri.queryParameters['group'];
      return _json(req, {
        'success': true,
        'data': (g == null || g == 'shop') ? [room()] : [],
      });
    }
    if (path == '/api/v1/log/list') {
      return _json(req, {
        'success': true,
        'data': {
          'total': 1,
          'data': [
            {
              'fileId': 'file-1',
              'name': 'log-1',
              'createdAt': '2026-12-14T06:00:00Z',
              'size': 1234,
              'tags': [
                {'key': 'title', 'value': 'Checkout bug'},
                {'key': 'remark', 'value': 'repro steps'},
                {'key': 'name', 'value': 'Pixel 8'},
              ],
            },
          ],
        },
      });
    }
    if (path == '/api/v1/log/download') {
      if (req.uri.queryParameters['fileId'] != 'file-1') {
        req.response.statusCode = 404;
        return _json(req, {'success': false, 'message': 'no file'});
      }
      return _json(req, recording()['list']!);
    }
    if (path == '/api/v1/ws/room/join') {
      lastSocketAuth = auth;
      lastSocketQuery = req.uri.query;
      final ok =
          req.uri.queryParameters['userId'] == 'Debugger' &&
          req.uri.queryParameters['address'] == 'room-abc123';
      if (!ok || refuseJoin) {
        req.response.statusCode = 400;
        return req.response.close();
      }
      final ws = await WebSocketTransformer.upgrade(req);
      sockets.add(ws);
      _socket(ws);
      return;
    }
    req.response.statusCode = 404;
    await req.response.close();
  }

  void _socket(WebSocket ws) {
    if (rejectJoin) {
      ws.add(
        jsonEncode({
          'type': 'error',
          'content': {'code': 'WrongSecretError'},
        }),
      );
      return;
    }
    ws.add(
      jsonEncode({
        'type': 'connect',
        'content': {
          'selfConnection': {'address': 'dbg1', 'userId': 'Debugger'},
          'roomConnections': [
            if (deviceOnline) {'address': 'dev1', 'userId': 'Client'},
          ],
        },
      }),
    );
    ws.listen((raw) async {
      final f = (jsonDecode(raw as String) as Map).cast<String, Object?>();
      received.add(f);
      if (f['type'] != 'message') return;
      final data = ((f['content'] as Map)['data'] as Map);
      if (data['type'] == 'debugger-online') {
        await Future<void>.delayed(replyDelay);
        for (final m in [...device(), ...extra]) {
          ws.add(
            jsonEncode({
              'type': 'message',
              'content': {
                'data': m,
                'from': {'address': 'dev1'},
                'to': {'address': 'dbg1'},
              },
            }),
          );
        }
      }
    });
  }

  void _json(HttpRequest req, Object body) {
    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode(body));
    req.response.close();
  }
}
