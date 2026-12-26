import 'package:chopper/chopper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy_chopper/logspy_chopper.dart';

class _FakeChain<T> implements Chain<T> {
  _FakeChain(this.request, this._response);

  @override
  final Request request;
  final Response<T> _response;

  @override
  Future<Response<T>> proceed(Request request) async => _response;
}

void main() {
  tearDown(LogSpyRuntime.reset);

  test('records Chopper request and response without altering them', () async {
    final runtime = LogSpyRuntime.forTest(
      const LogSpyConfig(enabled: true, server: 'localhost:1'),
      activate: true,
    );
    const interceptor = LogSpyChopperInterceptor();
    final req = Request('GET', Uri.parse('/users'), Uri.parse('https://api.example.com'));
    final expected = Response<String>(http.Response('{"ok":true}', 200), '{"ok":true}');

    final actual = await interceptor.intercept(_FakeChain(req, expected));
    expect(actual.statusCode, 200);
    final entry = runtime.store.requests.single;
    expect(entry.source, 'chopper');
    expect(entry.status, 200);
  });
}
