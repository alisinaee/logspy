import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy_dio/logspy_dio.dart';

class _FakeAdapter implements HttpClientAdapter {
  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    if (path == '/fail') {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'no network',
      );
    }
    final ok = path == '/ok';
    return ResponseBody.fromString(
      ok ? jsonEncode({'hello': 'world'}) : jsonEncode({'error': 'missing'}),
      ok ? 200 : 404,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

class _Spy extends Interceptor {
  Object? seenData;
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    seenData = options.data;
    handler.next(options);
  }
}

class _Retry extends Interceptor {
  _Retry(this.dio);

  final Dio dio;

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final options = err.requestOptions..path = '/ok';
    handler.resolve(await dio.fetch<dynamic>(options));
  }
}

Dio _dio([List<Interceptor> after = const []]) {
  final dio = Dio(BaseOptions(baseUrl: 'http://example.test'));
  dio.httpClientAdapter = _FakeAdapter();
  dio.interceptors.add(LogSpyDioInterceptor());
  dio.interceptors.addAll(after);
  return dio;
}

LogSpyRuntime _on() => LogSpyRuntime.forTest(
      const LogSpyConfig(enabled: true, server: 'localhost:1'),
      activate: true,
    );

void main() {
  tearDown(LogSpyRuntime.reset);

  test('LOGSPY off: requests succeed and nothing is recorded', () async {
    final res = await _dio().get<dynamic>('/ok');
    expect(res.statusCode, 200);
    expect(res.data, {'hello': 'world'});
  });

  test('records a 200 JSON response once', () async {
    final runtime = _on();
    final res = await _dio().post<dynamic>('/ok', data: {'a': 1});
    expect(res.data, {'hello': 'world'});
    expect(runtime.store.requests, hasLength(1));
    final e = runtime.store.requests.single;
    expect(e.method, 'POST');
    expect(e.status, 200);
    expect(e.responseBody, contains('hello'));
    expect(e.requestBody, contains('"a"'));
  });

  test('records a 404 as a response and rejects to the caller', () async {
    final runtime = _on();
    await expectLater(
      _dio().get<dynamic>('/missing'),
      throwsA(isA<DioException>()),
    );
    final e = runtime.store.requests.single;
    expect(e.status, 404);
    expect(e.responseBody, contains('missing'));
  });

  test('redacts the Authorization header', () async {
    final runtime = _on();
    await _dio().get<dynamic>(
      '/ok',
      options: Options(headers: {'Authorization': 'Bearer secret'}),
    );
    final headers = runtime.store.requests.single.requestHeaders;
    final auth = headers.firstWhere(
      (h) => h.key.toLowerCase() == 'authorization',
    );
    expect(auth.value, '<redacted>');
  });

  test('a later interceptor sees the original request data', () async {
    _on();
    final spy = _Spy();
    await _dio([spy]).post<dynamic>('/ok', data: {'a': 1});
    expect(spy.seenData, {'a': 1});
  });

  test('connection error records a failed row and reaches the caller', () async {
    final runtime = _on();
    await expectLater(
      _dio().get<dynamic>('/fail'),
      throwsA(isA<DioException>()),
    );
    final e = runtime.store.requests.single;
    expect(e.error, isNotNull);
    expect(e.isDone, isTrue);
  });

  test('a retry that sends the same options again leaves no row pending', () async {
    final runtime = _on();
    final dio = Dio(BaseOptions(baseUrl: 'http://example.test'))
      ..httpClientAdapter = _FakeAdapter();
    // Added before LOGSPY, so it re-sends before LOGSPY sees the error.
    dio.interceptors.add(_Retry(dio));
    dio.interceptors.add(LogSpyDioInterceptor());

    final res = await dio.get<dynamic>('/missing');

    expect(res.statusCode, 200);
    final rows = runtime.store.requests;
    expect(rows, hasLength(2));
    expect(rows.every((r) => r.isDone), isTrue);
    expect(rows.first.error, 'Sent again by another interceptor');
    expect(rows.last.status, 200);
  });

  test('secrets in the query, body, form and response stay out of the record', () async {
    final runtime = _on();
    final sent = _Spy();
    final dio = _dio([sent]);
    await dio.post<dynamic>('/ok?access_token=SECRET', data: {'password': 'SECRET'});
    // Dio still sends what the app gave it.
    expect(sent.seenData, {'password': 'SECRET'});
    await dio.post<dynamic>(
      '/ok',
      data: {'client_secret': 'SECRET'},
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    await dio.post<dynamic>('/ok', data: FormData.fromMap({'pwd': 'SECRET\nSECRET', 'a': 'b'}));
    await dio.post<dynamic>('/ok', data: 'refresh_token=SECRET&a=b');
    final entries = runtime.store.requests;
    expect(entries, hasLength(4));
    for (final e in entries) {
      final wire = jsonEncode(e.toWire());
      expect(wire, isNot(contains('SECRET')));
      expect(wire, contains('redacted'));
    }
  });

  for (final (name, base) in [
    ('with the default content type', BaseOptions()),
    // Dio puts the real type there after the interceptors ran.
    ('when the app asks for JSON', BaseOptions(contentType: Headers.jsonContentType)),
  ]) {
    test('a secret form field is hidden as a whole $name', () async {
      final runtime = _on();
      final sent = _Spy();
      final dio = Dio(base..baseUrl = 'http://example.test')
        ..httpClientAdapter = _FakeAdapter()
        ..interceptors.addAll([LogSpyDioInterceptor(), sent]);
      final form = FormData.fromMap({
        'full name': 'Sara',
        'password': 'abc&SECRET=1',
        'client_secret': '-----BEGIN KEY-----\nSECRETlast==\nSECRET',
        'avatar': MultipartFile.fromBytes([1, 2, 3], filename: 'me.png'),
      });
      await dio.post<dynamic>('/ok', data: form);
      await dio.post<dynamic>('/ok', data: FormData.fromMap({'password': 'abc&SECRET'}));

      final rows = runtime.store.requests;
      expect(
        rows.first.requestBody,
        'full name=Sara\npassword=<redacted>\nclient_secret=<redacted>\navatar=@me.png (3 bytes)',
      );
      expect(rows.last.requestBody, 'password=<redacted>');
      expect(rows.first.toWire()['requestPayload'], [
        ['full name', 'Sara'],
        ['password', '<redacted>'],
        ['client_secret', '<redacted>'],
        ['avatar', '(file name="me.png" size=3)'],
      ]);
      for (final row in rows) {
        final types = row.requestHeaders.where((h) => h.key.toLowerCase() == 'content-type');
        expect(types.map((h) => h.value), ['multipart/form-data']);
      }
    });
  }

  test('a secret response field is redacted, the app still reads it', () async {
    final runtime = LogSpyRuntime.forTest(
      const LogSpyConfig(
        enabled: true,
        server: 'localhost:1',
        capture: LogSpyCapture(redactBodyKeys: {'hello'}),
      ),
      activate: true,
    );
    final response = await _dio().get<dynamic>('/ok');
    expect(response.data, {'hello': 'world'});
    expect(runtime.store.requests.single.responseBody, '{"hello":"<redacted>"}');
  });
}
