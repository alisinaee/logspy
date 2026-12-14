import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../core/runtime.dart';
import 'recorder.dart';

HttpOverrides? _previous;
_LogSpyHttpOverrides? _ours;

/// Records every `dart:io` [HttpClient] request by installing
/// [HttpOverrides.global]. Any override set before keeps working: LOGSPY
/// asks it for the client and wraps the result.
void installIoHttpCapture(LogSpyRuntime runtime) {
  _previous = HttpOverrides.current;
  _ours = _LogSpyHttpOverrides(runtime, _previous);
  HttpOverrides.global = _ours;
}

/// Puts the earlier override back, unless someone replaced LOGSPY's since.
void uninstallIoHttpCapture() {
  if (_ours != null && identical(HttpOverrides.current, _ours)) {
    HttpOverrides.global = _previous;
  }
  _ours = null;
}

class _LogSpyHttpOverrides extends HttpOverrides {
  _LogSpyHttpOverrides(this.runtime, this.previous);

  final LogSpyRuntime runtime;
  final HttpOverrides? previous;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final inner = previous?.createHttpClient(context) ?? super.createHttpClient(context);
    return _CapturingClient(inner, runtime.network);
  }

  @override
  String findProxyFromEnvironment(Uri url, Map<String, String>? environment) =>
      previous?.findProxyFromEnvironment(url, environment) ??
      super.findProxyFromEnvironment(url, environment);
}

class _CapturingClient implements HttpClient {
  _CapturingClient(this._inner, this._recorder);

  final HttpClient _inner;
  final NetworkRecorder _recorder;

  Future<HttpClientRequest> _wrap(
    Future<HttpClientRequest> opening,
    String method,
    Uri Function() url,
  ) {
    return opening.then((request) {
      try {
        if (!_recorder.wants(request.uri) || _recorder.takeClaim(request.method, request.uri)) {
          return request;
        }
        return _CapturingRequest(request, _recorder);
      } catch (_) {
        return request;
      }
    }, onError: (Object error, StackTrace stack) {
      // Connection refused, DNS, TLS: no request object exists, but the
      // panel should still show the attempt.
      try {
        final uri = url();
        if (_recorder.wants(uri) && !_recorder.takeClaim(method, uri)) {
          _recorder.start(method: method, url: uri, source: 'io')?.fail(error);
        }
      } catch (_) {}
      Error.throwWithStackTrace(error, stack);
    });
  }

  Uri _hostUri(String host, int port, String path) {
    final query = path.indexOf('?');
    return Uri(
      scheme: port == 443 ? 'https' : 'http',
      host: host,
      port: port,
      path: query < 0 ? path : path.substring(0, query),
      query: query < 0 ? null : path.substring(query + 1),
    );
  }

  @override
  Future<HttpClientRequest> open(String method, String host, int port, String path) =>
      _wrap(_inner.open(method, host, port, path), method, () => _hostUri(host, port, path));
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      _wrap(_inner.openUrl(method, url), method, () => url);
  @override
  Future<HttpClientRequest> get(String host, int port, String path) =>
      _wrap(_inner.get(host, port, path), 'GET', () => _hostUri(host, port, path));
  @override
  Future<HttpClientRequest> getUrl(Uri url) => _wrap(_inner.getUrl(url), 'GET', () => url);
  @override
  Future<HttpClientRequest> post(String host, int port, String path) =>
      _wrap(_inner.post(host, port, path), 'POST', () => _hostUri(host, port, path));
  @override
  Future<HttpClientRequest> postUrl(Uri url) => _wrap(_inner.postUrl(url), 'POST', () => url);
  @override
  Future<HttpClientRequest> put(String host, int port, String path) =>
      _wrap(_inner.put(host, port, path), 'PUT', () => _hostUri(host, port, path));
  @override
  Future<HttpClientRequest> putUrl(Uri url) => _wrap(_inner.putUrl(url), 'PUT', () => url);
  @override
  Future<HttpClientRequest> delete(String host, int port, String path) =>
      _wrap(_inner.delete(host, port, path), 'DELETE', () => _hostUri(host, port, path));
  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => _wrap(_inner.deleteUrl(url), 'DELETE', () => url);
  @override
  Future<HttpClientRequest> patch(String host, int port, String path) =>
      _wrap(_inner.patch(host, port, path), 'PATCH', () => _hostUri(host, port, path));
  @override
  Future<HttpClientRequest> patchUrl(Uri url) => _wrap(_inner.patchUrl(url), 'PATCH', () => url);
  @override
  Future<HttpClientRequest> head(String host, int port, String path) =>
      _wrap(_inner.head(host, port, path), 'HEAD', () => _hostUri(host, port, path));
  @override
  Future<HttpClientRequest> headUrl(Uri url) => _wrap(_inner.headUrl(url), 'HEAD', () => url);

  @override
  bool get autoUncompress => _inner.autoUncompress;
  @override
  set autoUncompress(bool value) => _inner.autoUncompress = value;
  @override
  Duration? get connectionTimeout => _inner.connectionTimeout;
  @override
  set connectionTimeout(Duration? value) => _inner.connectionTimeout = value;
  @override
  Duration get idleTimeout => _inner.idleTimeout;
  @override
  set idleTimeout(Duration value) => _inner.idleTimeout = value;
  @override
  int? get maxConnectionsPerHost => _inner.maxConnectionsPerHost;
  @override
  set maxConnectionsPerHost(int? value) => _inner.maxConnectionsPerHost = value;
  @override
  String? get userAgent => _inner.userAgent;
  @override
  set userAgent(String? value) => _inner.userAgent = value;

  @override
  set authenticate(Future<bool> Function(Uri url, String scheme, String? realm)? f) =>
      _inner.authenticate = f;
  @override
  set authenticateProxy(
    Future<bool> Function(String host, int port, String scheme, String? realm)? f,
  ) =>
      _inner.authenticateProxy = f;
  @override
  set badCertificateCallback(
          bool Function(X509Certificate cert, String host, int port)? callback) =>
      _inner.badCertificateCallback = callback;
  @override
  set connectionFactory(
    Future<ConnectionTask<Socket>> Function(Uri url, String? proxyHost, int? proxyPort)? f,
  ) =>
      _inner.connectionFactory = f;
  @override
  set findProxy(String Function(Uri url)? f) => _inner.findProxy = f;
  @override
  set keyLog(Function(String line)? callback) => _inner.keyLog = callback;

  @override
  void addCredentials(Uri url, String realm, HttpClientCredentials credentials) =>
      _inner.addCredentials(url, realm, credentials);
  @override
  void addProxyCredentials(
          String host, int port, String realm, HttpClientCredentials credentials) =>
      _inner.addProxyCredentials(host, port, realm, credentials);
  @override
  void close({bool force = false}) => _inner.close(force: force);

  // Members added to dart:io after this was written still compile; they are
  // not forwarded.
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('LOGSPY does not forward ${invocation.memberName}');
}

class _CapturingRequest implements HttpClientRequest {
  _CapturingRequest(this._inner, this._recorder);

  final HttpClientRequest _inner;
  final NetworkRecorder _recorder;
  final BytesBuilder _body = BytesBuilder();
  bool _bodyOver = false;
  bool _bodyStreamed = false;
  Future<HttpClientResponse>? _response;
  LogSpyNetworkCallHolder? _holder;

  int get _max => _recorder.runtime.config.capture.maxBodyBytes;

  void _record(List<int> bytes) {
    if (_bodyOver) return;
    if (_body.length + bytes.length > _max) {
      _bodyOver = true;
      _body.clear();
      return;
    }
    _body.add(bytes);
  }

  void _recordText(Object? value) {
    try {
      _record(encoding.encode(value.toString()));
    } catch (_) {}
  }

  Future<HttpClientResponse> _responseFuture() {
    return _response ??= _inner.done.then((response) {
      final call = _holder?.call;
      if (call == null) return response;
      try {
        final headers = <MapEntry<String, String>>[];
        response.headers.forEach((name, values) => headers.add(MapEntry(name, values.join(', '))));
        call.headers(
            status: response.statusCode, statusText: response.reasonPhrase, headers: headers);
        return _CapturingResponse(response, _holder!, _max);
      } catch (_) {
        return response;
      }
    }, onError: (Object error, StackTrace stack) {
      _holder?.call?.fail(error);
      Error.throwWithStackTrace(error, stack);
    });
  }

  void _begin() {
    if (_holder != null) return;
    try {
      final headers = <MapEntry<String, String>>[];
      _inner.headers.forEach((name, values) => headers.add(MapEntry(name, values.join(', '))));
      Object? body;
      if (_bodyOver) {
        body = '(body over the ${_max ~/ 1024} KB limit)';
      } else if (_body.isNotEmpty) {
        body = _body.toBytes();
      } else if (_bodyStreamed) {
        body = '(stream)';
      }
      _holder = LogSpyNetworkCallHolder(_recorder.start(
        method: _inner.method,
        url: _inner.uri,
        source: 'io',
        headers: headers,
        body: body,
      ));
    } catch (_) {
      _holder = LogSpyNetworkCallHolder(null);
    }
  }

  @override
  Future<HttpClientResponse> close() {
    _begin();
    final future = _responseFuture();
    _inner.close().ignore();
    return future;
  }

  @override
  Future<HttpClientResponse> get done => _responseFuture();

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {
    _holder?.call?.fail(exception ?? 'Aborted');
    _inner.abort(exception, stackTrace);
  }

  @override
  void add(List<int> data) {
    _record(data);
    _inner.add(data);
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) => _inner.addError(error, stackTrace);

  @override
  Future<void> addStream(Stream<List<int>> stream) {
    _bodyStreamed = true;
    return _inner.addStream(stream.map((chunk) {
      _record(chunk);
      return chunk;
    }));
  }

  @override
  Future<void> flush() => _inner.flush();

  @override
  void write(Object? object) {
    _recordText(object);
    _inner.write(object);
  }

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) {
    _recordText(objects.join(separator));
    _inner.writeAll(objects, separator);
  }

  @override
  void writeCharCode(int charCode) {
    _recordText(String.fromCharCode(charCode));
    _inner.writeCharCode(charCode);
  }

  @override
  void writeln([Object? object = '']) {
    _recordText('$object\n');
    _inner.writeln(object);
  }

  @override
  bool get bufferOutput => _inner.bufferOutput;
  @override
  set bufferOutput(bool value) => _inner.bufferOutput = value;
  @override
  int get contentLength => _inner.contentLength;
  @override
  set contentLength(int value) => _inner.contentLength = value;
  @override
  Encoding get encoding => _inner.encoding;
  @override
  set encoding(Encoding value) => _inner.encoding = value;
  @override
  bool get followRedirects => _inner.followRedirects;
  @override
  set followRedirects(bool value) => _inner.followRedirects = value;
  @override
  int get maxRedirects => _inner.maxRedirects;
  @override
  set maxRedirects(int value) => _inner.maxRedirects = value;
  @override
  bool get persistentConnection => _inner.persistentConnection;
  @override
  set persistentConnection(bool value) => _inner.persistentConnection = value;
  @override
  HttpConnectionInfo? get connectionInfo => _inner.connectionInfo;
  @override
  List<Cookie> get cookies => _inner.cookies;
  @override
  HttpHeaders get headers => _inner.headers;
  @override
  String get method => _inner.method;
  @override
  Uri get uri => _inner.uri;

  // Members added to dart:io after this was written still compile; they are
  // not forwarded.
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('LOGSPY does not forward ${invocation.memberName}');
}

/// Holds the call (or null when the request is not recorded) for a request
/// and its response.
class LogSpyNetworkCallHolder {
  /// Creates a holder.
  LogSpyNetworkCallHolder(this.call);

  /// The recorded call, or null.
  final LogSpyNetworkCall? call;
}

class _CapturingResponse extends Stream<List<int>> implements HttpClientResponse {
  _CapturingResponse(this._inner, this._holder, this._max);

  final HttpClientResponse _inner;
  final LogSpyNetworkCallHolder _holder;
  final int _max;

  late final Stream<List<int>> _stream = () {
    final buffer = BytesBuilder();
    var over = false;
    return _inner.transform<List<int>>(StreamTransformer.fromHandlers(
      handleData: (chunk, sink) {
        try {
          if (!over) {
            if (buffer.length + chunk.length > _max) {
              over = true;
              buffer.clear();
            } else {
              buffer.add(chunk);
            }
          }
        } catch (_) {}
        sink.add(chunk);
      },
      handleError: (error, stack, sink) {
        _holder.call?.fail(error);
        sink.addError(error, stack);
      },
      handleDone: (sink) {
        try {
          _holder.call?.complete(body: over ? null : buffer.takeBytes(), oversize: over);
        } catch (_) {}
        sink.close();
      },
    ));
  }();

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      _stream.listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  X509Certificate? get certificate => _inner.certificate;
  @override
  HttpClientResponseCompressionState get compressionState => _inner.compressionState;
  @override
  HttpConnectionInfo? get connectionInfo => _inner.connectionInfo;
  @override
  int get contentLength => _inner.contentLength;
  @override
  List<Cookie> get cookies => _inner.cookies;
  @override
  Future<Socket> detachSocket() => _inner.detachSocket();
  @override
  HttpHeaders get headers => _inner.headers;
  @override
  bool get isRedirect => _inner.isRedirect;
  @override
  bool get persistentConnection => _inner.persistentConnection;
  @override
  String get reasonPhrase => _inner.reasonPhrase;
  @override
  Future<HttpClientResponse> redirect([String? method, Uri? url, bool? followLoops]) =>
      _inner.redirect(method, url, followLoops);
  @override
  List<RedirectInfo> get redirects => _inner.redirects;
  @override
  int get statusCode => _inner.statusCode;

  // Members added to dart:io after this was written still compile; they are
  // not forwarded.
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('LOGSPY does not forward ${invocation.memberName}');
}
