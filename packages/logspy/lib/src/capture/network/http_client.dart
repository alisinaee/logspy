import 'dart:async';

import 'package:http/http.dart' as http;

import '../../core/runtime.dart';
import '../../platform/http_response.dart';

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
      // Redacted here, field by field, where a value's line breaks are known.
      final secret = {
        for (final k in recorder.runtime.config.capture.redactBodyKeys) k.toLowerCase(),
      };
      body = [
        for (final f in request.fields.entries)
          '${f.key}=${secret.contains(f.key.toLowerCase()) ? '<redacted>' : f.value}',
        for (final f in request.files) '${f.field}=@${f.filename ?? 'file'} (${f.length} bytes)',
      ].join('\n');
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
    final max = recorder.runtime.config.capture.maxBodyBytes;
    final chunks = <int>[];
    var over = false;
    final stream = response.stream.transform<List<int>>(
      StreamTransformer.fromHandlers(
        handleData: (chunk, sink) {
          if (!over) {
            if (chunks.length + chunk.length > max) {
              over = true;
              chunks.clear();
            } else {
              chunks.addAll(chunk);
            }
          }
          sink.add(chunk);
        },
        handleError: (error, stack, sink) {
          call.fail(error);
          sink.addError(error, stack);
        },
        handleDone: (sink) {
          call.complete(body: over ? null : chunks, oversize: over);
          sink.close();
        },
      ),
    );
    return wrapResponse(response, http.ByteStream(stream));
  }

  @override
  void close() => _inner.close();
}
