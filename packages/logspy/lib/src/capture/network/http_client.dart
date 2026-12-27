import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/runtime.dart';
import '../../platform/http_response.dart';
import 'form_body.dart';
import 'response_tap.dart';

/// A `package:http` client that records every request in LOGSPY.
///
/// ```dart
/// final client = LogSpyHttpClient(http.Client());
/// ```
///
/// When LOGSPY is off it only forwards to [inner]. On Android, iOS and
/// desktop, requests made through this wrapper are not recorded a second
/// time by the `dart:io` capture.
class LogSpyHttpClient extends http.BaseClient {
  /// Wraps [inner], or a new `http.Client()` when null.
  LogSpyHttpClient([http.Client? inner]) : _inner = inner ?? http.Client();

  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final recorder = LogSpyRuntime.instance?.network;
    if (recorder == null) return _inner.send(request);
    Object? body;
    if (request is http.Request) {
      body = request.bodyBytes;
    } else if (request is http.MultipartRequest) {
      body = LogSpyFormBody(
        fields: request.fields.entries,
        files: [
          for (final f in request.files) (field: f.field, filename: f.filename, length: f.length),
        ],
      );
    } else {
      body = '(stream)';
    }
    final call = recorder.start(
      method: request.method,
      url: request.url,
      source: 'http',
      headers: request.headers.entries,
      body: body,
    );
    if (call == null) return _inner.send(request);
    final runtime = LogSpyRuntime.instance;
    final mock = (runtime != null && runtime.config.allowNetworkMock)
        ? runtime.mocks.match(request.method, request.url)
        : null;
    if (mock != null) {
      if (mock.delayMs > 0) {
        await Future<void>.delayed(Duration(milliseconds: mock.delayMs));
      }
      if (mock.error != null) {
        final err = http.ClientException(mock.error!, request.url);
        call.fail(err);
        throw err;
      }
      final bytes = utf8.encode(mock.body ?? '');
      call
        ..headers(status: mock.statusCode, statusText: 'Mocked', headers: mock.headers.entries)
        ..complete(body: mock.body ?? '', status: mock.statusCode);
      return http.StreamedResponse(
        Stream.value(bytes),
        mock.statusCode,
        headers: mock.headers,
        reasonPhrase: 'Mocked',
      );
    }
    final http.StreamedResponse response;
    try {
      // Claims only while [_inner] sends, so a client that never reaches
      // dart:io (Cupertino, Cronet, a mock) leaves no claim behind.
      response = await recorder.claimDuring(
        request.method,
        request.url,
        () => _inner.send(request),
      );
    } catch (error) {
      call.fail(error);
      rethrow;
    }
    call.headers(
      status: response.statusCode,
      statusText: response.reasonPhrase,
      headers: response.headers.entries,
    );
    if (hasNoBody(request.method, response.statusCode, response.contentLength)) call.complete();
    return wrapResponse(
      response,
      http.ByteStream(
        tapResponse(response.stream, call, call.maxBody, length: response.contentLength),
      ),
      onDetach: () => call.complete(reason: tookConnection),
    );
  }

  @override
  void close() => _inner.close();
}
