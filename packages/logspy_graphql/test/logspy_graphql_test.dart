import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gql/language.dart';
import 'package:gql_exec/gql_exec.dart';
import 'package:gql_link/gql_link.dart';
import 'package:http/http.dart' as http;
import 'package:logspy/logspy.dart';
import 'package:logspy/src/capture/network/io_capture.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy_graphql/logspy_graphql.dart';

class _FakeLink extends Link {
  _FakeLink(this.response);
  final Response response;

  @override
  Stream<Response> request(Request request, [NextLink? forward]) => Stream.value(response);
}

/// Sends the POST that `HttpLink` would, through `dart:io`.
class _PostLink extends Link {
  _PostLink(this.endpoint);
  final Uri endpoint;

  @override
  Stream<Response> request(Request request, [NextLink? forward]) async* {
    await http.post(endpoint, body: '{}');
    yield const Response(data: {}, response: {});
  }
}

/// A loopback endpoint with the `dart:io` capture on.
Future<(LogSpyRuntime, Uri)> _hooked() async {
  // flutter_test's overrides answer every request with status 400.
  final overrides = HttpOverrides.current;
  HttpOverrides.global = null;
  addTearDown(() => HttpOverrides.global = overrides);
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  server.listen((request) async {
    await request.drain<void>();
    request.response.write('{}');
    await request.response.close();
  });
  final runtime = LogSpyRuntime.forTest(
    const LogSpyConfig(enabled: true, server: 'localhost:1'),
    activate: true,
  );
  installIoHttpCapture(runtime);
  addTearDown(uninstallIoHttpCapture);
  return (runtime, Uri.parse('http://127.0.0.1:${server.port}/graphql'));
}

Request _operation(String document, [String? name]) =>
    Request(operation: Operation(document: parseString(document), operationName: name));

void main() {
  tearDown(LogSpyRuntime.reset);

  for (final (kind, document) in [
    ('query', 'query GetCart { cart { id } }'),
    ('mutation', 'mutation GetCart { clear }'),
  ]) {
    test('a $kind sent over HTTP has one row', () async {
      final (runtime, endpoint) = await _hooked();
      final link = Link.from([LogSpyGraphQLLink(endpoint: endpoint), _PostLink(endpoint)]);

      await link.request(_operation(document, 'GetCart')).first;

      expect(runtime.store.requests.single.source, 'graphql');
    });
  }

  for (final (kind, document) in [
    ('query', 'query Q { a }'),
    ('subscription', 'subscription S { b }'),
  ]) {
    test('a $kind that sends nothing leaves no claim behind', () async {
      final (runtime, endpoint) = await _hooked();
      final link = Link.from([
        LogSpyGraphQLLink(endpoint: endpoint),
        _FakeLink(const Response(data: {}, response: {})),
      ]);
      await link.request(_operation(document)).first;

      await http.post(endpoint, body: '{}');

      expect(runtime.store.requests.map((e) => e.source), ['graphql', 'io']);
    });
  }

  test("a POST from the app's own listen handler is recorded", () async {
    final (runtime, endpoint) = await _hooked();
    final link = Link.from([
      LogSpyGraphQLLink(endpoint: endpoint),
      _FakeLink(const Response(data: {}, response: {})),
    ]);
    final sent = Completer<void>();

    link.request(_operation('query Q { a }')).listen((_) async {
      await http.post(endpoint, body: '{}');
      sent.complete();
    });
    await sent.future;

    expect(runtime.store.requests.map((e) => e.source), ['graphql', 'io']);
  });

  test('captures operation name and flags GraphQL errors even on HTTP 200', () async {
    final runtime = LogSpyRuntime.forTest(
      const LogSpyConfig(enabled: true, server: 'localhost:1'),
      activate: true,
    );
    final link = Link.from([
      LogSpyGraphQLLink(endpoint: Uri.parse('https://api.example.com/graphql')),
      _FakeLink(
        const Response(
          data: {'cart': null},
          errors: [GraphQLError(message: 'Cart not found')],
          response: {},
        ),
      ),
    ]);

    final req = Request(
      operation: Operation(
        document: parseString('query GetCart { cart { id } }'),
        operationName: 'GetCart',
      ),
    );
    final res = await link.request(req).first;
    expect(res.errors, hasLength(1));

    final entry = runtime.store.requests.single;
    expect(entry.method, 'GQL');
    expect(entry.url.fragment, 'GetCart');
    expect(entry.isFailed, isTrue);
    expect(entry.source, 'graphql');
  });
}
