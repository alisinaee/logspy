import 'package:http/http.dart' as http;

/// [original] with [body] as its stream. A response that knows its final URL
/// (after redirects) still does. [onDetach] is for platforms with sockets.
http.StreamedResponse wrapResponse(
  http.StreamedResponse original,
  Stream<List<int>> body, {
  void Function()? onDetach,
}) {
  if (original case http.BaseResponseWithUrl(:final url)) {
    return _ResponseWithUrl(original, body, url);
  }
  return http.StreamedResponse(
    body,
    original.statusCode,
    contentLength: original.contentLength,
    request: original.request,
    headers: original.headers,
    isRedirect: original.isRedirect,
    persistentConnection: original.persistentConnection,
    reasonPhrase: original.reasonPhrase,
  );
}

class _ResponseWithUrl extends http.StreamedResponse implements http.BaseResponseWithUrl {
  _ResponseWithUrl(http.StreamedResponse original, Stream<List<int>> body, this.url)
      : super(
          body,
          original.statusCode,
          contentLength: original.contentLength,
          request: original.request,
          headers: original.headers,
          isRedirect: original.isRedirect,
          persistentConnection: original.persistentConnection,
          reasonPhrase: original.reasonPhrase,
        );

  @override
  final Uri url;
}
