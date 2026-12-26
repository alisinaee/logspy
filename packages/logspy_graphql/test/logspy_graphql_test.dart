import 'package:flutter_test/flutter_test.dart';
import 'package:gql/language.dart';
import 'package:gql_exec/gql_exec.dart';
import 'package:gql_link/gql_link.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy_graphql/logspy_graphql.dart';

class _FakeLink extends Link {
  _FakeLink(this.response);
  final Response response;

  @override
  Stream<Response> request(Request request, [NextLink? forward]) => Stream.value(response);
}

void main() {
  tearDown(LogSpyRuntime.reset);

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
