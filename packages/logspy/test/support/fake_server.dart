// A LOGSPY server and an app backend in one, on localhost. VM tests only.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

class FakeServer {
  FakeServer._(this._server) {
    _server.listen(_handle);
  }

  static Future<FakeServer> start() async =>
      FakeServer._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;

  /// Text frames the device sent over the LOGSPY socket.
  final List<String> frames = [];

  /// Bodies of recording uploads.
  final List<String> uploads = [];

  /// Status the upload endpoint answers with.
  int uploadStatus = 200;

  String get address => '127.0.0.1:${_server.port}';

  Future<void> _handle(HttpRequest request) async {
    final path = request.uri.path;
    if (WebSocketTransformer.isUpgradeRequest(request)) {
      final socket = await WebSocketTransformer.upgrade(
        request,
        protocolSelector: (protocols) => protocols.first,
      );
      if (path.contains('/ws/room/join')) {
        socket.listen((data) => frames.add(data as String));
      } else {
        // An echo, with a few commands.
        socket.listen((data) {
          if (data == 'bye') {
            unawaited(socket.close(4001, 'told to'));
          } else {
            socket.add(data);
          }
        });
      }
      return;
    }
    final body = await utf8.decoder.bind(request).join();
    final response = request.response;
    response.headers.contentType = ContentType.json;
    if (path.endsWith('/room/create')) {
      response.write('{"data":{"address":"room1","name":"d"}}');
    } else if (path.endsWith('/log/upload')) {
      uploads.add(body);
      response.statusCode = uploadStatus;
      response.write('{"success":true}');
    } else {
      response.headers.set('location', '/next?access_token=SECRET-location');
      response.write(
        '{"ok":true,"access_token":"SECRET-response","nested":[{"Password":"SECRET-nested"}]}',
      );
    }
    await response.close();
  }

  /// The items of an uploaded recording, inflated.
  String uploadedItems(int index) {
    final body = uploads[index];
    final start = body.indexOf('[{');
    final items = jsonDecode(body.substring(start, body.lastIndexOf('}]') + 2)) as List<dynamic>;
    return [
      for (final item in items.cast<Map<String, dynamic>>())
        jsonEncode({
          'type': item['type'],
          'data': item['data'] is String
              ? jsonDecode(utf8.decode(zlib.decode((item['data'] as String).codeUnits)))
              : item['data'],
        }),
    ].join('\n');
  }

  Future<void> close() => _server.close(force: true);
}

/// Waits until [test] is true.
Future<void> until(bool Function() test) async {
  for (var i = 0; i < 500; i++) {
    if (test()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  throw StateError('Timed out');
}
