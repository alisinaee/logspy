import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'http_response_stub.dart' as plain;

/// [original] with [body] as its stream. A response that knows its final URL
/// (after redirects) still does, and an [IOStreamedResponse] stays one, so
/// `detachSocket` keeps working.
http.StreamedResponse wrapResponse(http.StreamedResponse original, Stream<List<int>> body) {
  if (original is! IOStreamedResponse) return plain.wrapResponse(original, body);
  if (original case http.BaseResponseWithUrl(:final url)) {
    return _IoResponseWithUrl(original, body, url);
  }
  return _IoResponse(original, body);
}

class _IoResponse extends IOStreamedResponse {
  _IoResponse(this._original, Stream<List<int>> body)
      : super(
          body,
          _original.statusCode,
          contentLength: _original.contentLength,
          request: _original.request,
          headers: _original.headers,
          isRedirect: _original.isRedirect,
          persistentConnection: _original.persistentConnection,
          reasonPhrase: _original.reasonPhrase,
        );

  final IOStreamedResponse _original;

  @override
  Future<Socket> detachSocket() => _original.detachSocket();
}

class _IoResponseWithUrl extends _IoResponse implements http.BaseResponseWithUrl {
  _IoResponseWithUrl(super.original, super.body, this.url);

  @override
  final Uri url;
}
