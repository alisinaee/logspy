import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'http_response_stub.dart' as plain;

/// [original] with [body] as its stream. A response that knows its final URL
/// (after redirects) still does, and an [IOStreamedResponse] stays one, so
/// `detachSocket` keeps working. [onDetach] is told when the app calls it.
http.StreamedResponse wrapResponse(
  http.StreamedResponse original,
  Stream<List<int>> body, {
  void Function()? onDetach,
}) {
  if (original is! IOStreamedResponse) return plain.wrapResponse(original, body);
  if (original case http.BaseResponseWithUrl(:final url)) {
    return _IoResponseWithUrl(original, body, onDetach, url);
  }
  return _IoResponse(original, body, onDetach);
}

class _IoResponse extends IOStreamedResponse {
  _IoResponse(this._original, Stream<List<int>> body, this._onDetach)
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
  final void Function()? _onDetach;

  @override
  Future<Socket> detachSocket() {
    _onDetach?.call();
    return _original.detachSocket();
  }
}

class _IoResponseWithUrl extends _IoResponse implements http.BaseResponseWithUrl {
  _IoResponseWithUrl(super.original, super.body, super.onDetach, this.url);

  @override
  final Uri url;
}
