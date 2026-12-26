/// Read-only GraphQL `Link` adapter for LOGSPY.
///
/// ```dart
/// final link = Link.from([
///   LogSpyGraphQLLink(endpoint: Uri.parse('https://api.example.com/graphql')),
///   HttpLink('https://api.example.com/graphql'),
/// ]);
/// ```
library;

import 'dart:async';
import 'dart:convert';

import 'package:gql/language.dart';
import 'package:gql_exec/gql_exec.dart';
import 'package:gql_link/gql_link.dart';
import 'package:logspy/integration.dart';

/// Records GraphQL operations, variables, responses, and `errors[]` payloads
/// in LOGSPY without altering requests or responses.
class LogSpyGraphQLLink extends Link {
  /// Creates a [LogSpyGraphQLLink] reporting operations under [endpoint].
  const LogSpyGraphQLLink({required this.endpoint});

  /// GraphQL endpoint URI used for display and URL-limit/ignore matching.
  final Uri endpoint;

  @override
  Stream<Response> request(Request request, [NextLink? forward]) {
    if (forward == null) {
      throw StateError('LogSpyGraphQLLink requires a following Link.');
    }
    if (!LogSpyIntegration.isActive) return forward(request);

    final opName = request.operation.operationName ?? 'Anonymous';
    final url = endpoint.replace(fragment: opName);
    LogSpyNetworkCall? call;
    try {
      call = LogSpyIntegration.startRequest(
        method: 'GQL',
        url: url,
        source: 'graphql',
        body: {
          'operationName': opName,
          'variables': request.variables,
          'query': printNode(request.operation.document),
        },
      );
    } catch (_) {
      // Recording must never break GraphQL execution.
    }

    final stream = forward(request);
    if (call == null) return stream;

    final activeCall = call;
    return stream.transform(
      StreamTransformer<Response, Response>.fromHandlers(
        handleData: (response, sink) {
          try {
            final errors = response.errors;
            final payload = <String, Object?>{
              if (response.data != null) 'data': response.data,
              if (errors != null && errors.isNotEmpty)
                'errors': [for (final e in errors) e.message],
            };
            if (errors != null && errors.isNotEmpty) {
              activeCall
                ..headers(status: 400, statusText: 'GraphQL Error')
                ..complete(
                  body: jsonEncode(payload),
                  status: 400,
                  reason: 'GraphQL errors (${errors.length})',
                );
            } else {
              activeCall
                ..headers(status: 200, statusText: 'OK')
                ..complete(body: jsonEncode(payload), status: 200);
            }
          } catch (_) {}
          sink.add(response);
        },
        handleError: (error, stackTrace, sink) {
          try {
            activeCall.fail(error);
          } catch (_) {}
          sink.addError(error, stackTrace);
        },
      ),
    );
  }
}
