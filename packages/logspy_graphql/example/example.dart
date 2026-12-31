// Shows GraphQL operations and errors in LOGSPY.
//
// Run it with:
//   flutter run --dart-define=LOGSPY_ENABLED=true --dart-define=LOGSPY_SERVER=192.168.1.20:6752
// ignore_for_file: public_member_api_docs
import 'package:gql/language.dart';
import 'package:gql_exec/gql_exec.dart';
import 'package:gql_link/gql_link.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy_graphql/logspy_graphql.dart';

class _ExampleLink extends Link {
  const _ExampleLink();

  @override
  Stream<Response> request(Request request, [NextLink? forward]) => Stream.value(
        const Response(
          data: {
            'viewer': {'name': 'Demo'}
          },
          response: {},
        ),
      );
}

Future<void> main() => LogSpy.run(() async {
      final endpoint = Uri.parse('https://api.example.com/graphql');
      // In your app, place HttpLink(endpoint.toString()) after LogSpyGraphQLLink.
      final link = Link.from([
        LogSpyGraphQLLink(endpoint: endpoint),
        const _ExampleLink(),
      ]);
      final req = Request(
        operation: Operation(
          document: parseString('query GetViewer { viewer { name } }'),
          operationName: 'GetViewer',
        ),
      );
      await link.request(req).first;
    });
