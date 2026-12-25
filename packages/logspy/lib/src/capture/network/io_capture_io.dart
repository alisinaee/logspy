import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../core/runtime.dart';
import 'body_limit.dart';
import 'recorder.dart';
import 'response_tap.dart';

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

/// Installs or removes the capture as the rules say now. An override that
/// another one has wrapped stays, and records nothing while it is off.
void syncIoHttpCapture(LogSpyRuntime runtime, {required bool on}) {
  if (on) {
    if (_ours == null) installIoHttpCapture(runtime);
  } else if (identical(HttpOverrides.current, _ours)) {
    uninstallIoHttpCapture();
  }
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

  // The row starts here and not with the connection: when a server cannot be
  // reached, waiting for it is what the app is busy with.
  Future<HttpClientRequest> _wrap(
    String method,
    Uri Function() url,
    Future<HttpClientRequest> Function() open,
  ) {
    final call = _start(method, url);
    final Future<HttpClientRequest> opening;
    try {
      opening = open();
    } catch (error) {
      call?.fail(error);
      rethrow;
    }
    if (call == null) return opening;
    return opening.then(
      (request) => _CapturingRequest(request, call),
      onError: (Object error, StackTrace stack) {
        call.fail(error);
        Error.throwWithStackTrace(error, stack);
      },
    );
  }

  LogSpyNetworkCall? _start(String method, Uri Function() url) {
    try {
      final uri = url().removeFragment();
      if (!_recorder.runtime.capture.ioHttpClient) return null;
      if (!_recorder.wants(uri) || _recorder.takeClaim(method, uri)) return null;
      return _recorder.start(method: method, url: uri, source: 'io');
    } catch (_) {
      return null;
    }
  }

  // As dart:io builds it, whatever the port.
  Uri _hostUri(String host, int port, String path) {
    final end = path.indexOf('#');
    final target = end < 0 ? path : path.substring(0, end);
    final query = target.indexOf('?');
    return Uri(
      scheme: 'http',
      host: host,
      port: port,
      path: query < 0 ? target : target.substring(0, query),
      query: query < 0 ? null : target.substring(query + 1),
    );
  }

  @override
  Future<HttpClientRequest> open(String method, String host, int port, String path) => _wrap(
        method,
        () => _hostUri(host, port, path),
        () => _inner.open(method, host, port, path),
      );
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      _wrap(method, () => url, () => _inner.openUrl(method, url));
  @override
  Future<HttpClientRequest> get(String host, int port, String path) =>
      _wrap('GET', () => _hostUri(host, port, path), () => _inner.get(host, port, path));
  @override
  Future<HttpClientRequest> getUrl(Uri url) => _wrap('GET', () => url, () => _inner.getUrl(url));
  @override
  Future<HttpClientRequest> post(String host, int port, String path) =>
      _wrap('POST', () => _hostUri(host, port, path), () => _inner.post(host, port, path));
  @override
  Future<HttpClientRequest> postUrl(Uri url) => _wrap('POST', () => url, () => _inner.postUrl(url));
  @override
  Future<HttpClientRequest> put(String host, int port, String path) =>
      _wrap('PUT', () => _hostUri(host, port, path), () => _inner.put(host, port, path));
  @override
  Future<HttpClientRequest> putUrl(Uri url) => _wrap('PUT', () => url, () => _inner.putUrl(url));
  @override
  Future<HttpClientRequest> delete(String host, int port, String path) =>
      _wrap('DELETE', () => _hostUri(host, port, path), () => _inner.delete(host, port, path));
  @override
  Future<HttpClientRequest> deleteUrl(Uri url) =>
      _wrap('DELETE', () => url, () => _inner.deleteUrl(url));
  @override
  Future<HttpClientRequest> patch(String host, int port, String path) =>
      _wrap('PATCH', () => _hostUri(host, port, path), () => _inner.patch(host, port, path));
  @override
  Future<HttpClientRequest> patchUrl(Uri url) =>
      _wrap('PATCH', () => url, () => _inner.patchUrl(url));
  @override
  Future<HttpClientRequest> head(String host, int port, String path) =>
      _wrap('HEAD', () => _hostUri(host, port, path), () => _inner.head(host, port, path));
  @override
  Future<HttpClientRequest> headUrl(Uri url) => _wrap('HEAD', () => url, () => _inner.headUrl(url));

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
  _CapturingRequest(this._inner, this._call) : _body = CappedBytes(_call.maxBody);

  final HttpClientRequest _inner;
  final LogSpyNetworkCall _call;
  final CappedBytes _body;
  bool _bodyStreamed = false;
  bool _sent = false;
  Future<HttpClientResponse>? _response;

  void _record(List<int> bytes) => _body.add(bytes);

  void _recordText(Object? value) {
    try {
      _record(encoding.encode(value.toString()));
    } catch (_) {}
  }

  Future<HttpClientResponse> _responseFuture() {
    return _response ??= _inner.done.then((response) {
      try {
        final headers = <MapEntry<String, String>>[];
        response.headers.forEach((name, values) => headers.add(MapEntry(name, values.join(', '))));
        _call.headers(
            status: response.statusCode, statusText: response.reasonPhrase, headers: headers);
        if (hasNoBody(_inner.method, response.statusCode, response.contentLength)) {
          _call.complete();
        }
        return _CapturingResponse(response, _call);
      } catch (_) {
        return response;
      }
    }, onError: (Object error, StackTrace stack) {
      _call.fail(error);
      Error.throwWithStackTrace(error, stack);
    });
  }

  void _send() {
    if (_sent) return;
    _sent = true;
    try {
      final headers = <MapEntry<String, String>>[];
      _inner.headers.forEach((name, values) => headers.add(MapEntry(name, values.join(', '))));
      Object? body;
      if (_body.isCut) {
        body = LogSpyPartialBody(_body.bytes, _body.total);
      } else if (_body.total > 0) {
        body = _body.bytes;
      } else if (_bodyStreamed) {
        body = '(stream)';
      }
      _call.sent(headers: headers, body: body);
    } catch (_) {}
  }

  @override
  Future<HttpClientResponse> close() {
    _send();
    final future = _responseFuture();
    _inner.close().ignore();
    return future;
  }

  @override
  Future<HttpClientResponse> get done => _responseFuture();

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {
    _call.fail(exception ?? 'Aborted');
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

class _CapturingResponse extends Stream<List<int>> implements HttpClientResponse {
  _CapturingResponse(this._inner, this._call);

  final HttpClientResponse _inner;
  final LogSpyNetworkCall _call;

  late final Stream<List<int>> _stream = tapResponse(
    _inner,
    _call,
    _call.maxBody,
    length: _inner.contentLength,
  );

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
  Future<Socket> detachSocket() {
    _call.complete(reason: tookConnection);
    return _inner.detachSocket();
  }

  @override
  HttpHeaders get headers => _inner.headers;
  @override
  bool get isRedirect => _inner.isRedirect;
  @override
  bool get persistentConnection => _inner.persistentConnection;
  @override
  String get reasonPhrase => _inner.reasonPhrase;
  @override
  Future<HttpClientResponse> redirect([String? method, Uri? url, bool? followLoops]) {
    _call.complete(reason: stoppedReading);
    return _inner.redirect(method, url, followLoops);
  }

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
