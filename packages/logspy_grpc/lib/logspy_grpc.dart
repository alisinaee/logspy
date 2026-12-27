/// Read-only gRPC `ClientInterceptor` for LOGSPY.
///
/// ```dart
/// final client = MyServiceClient(channel, interceptors: [
///   LogSpyGrpcInterceptor(host: 'api.example.com'),
/// ]);
/// ```
library;

import 'dart:async';

import 'package:grpc/grpc.dart';
import 'package:logspy/integration.dart';

/// Records unary and streaming gRPC calls in LOGSPY without altering metadata,
/// messages, or errors.
class LogSpyGrpcInterceptor extends ClientInterceptor {
  /// Creates a [LogSpyGrpcInterceptor] reporting calls under [host].
  LogSpyGrpcInterceptor({this.host = 'grpc.local'});

  /// Host name used when building display URIs (`grpc://<host><method.path>`).
  final String host;

  Uri _uriOf(ClientMethod<dynamic, dynamic> method) =>
      Uri(scheme: 'grpc', host: host, path: method.path);

  @override
  ResponseFuture<R> interceptUnary<Q, R>(
    ClientMethod<Q, R> method,
    Q request,
    CallOptions options,
    ClientUnaryInvoker<Q, R> invoker,
  ) {
    final response = invoker(method, request, options);
    if (!LogSpyIntegration.isActive) return response;

    try {
      final call = LogSpyIntegration.startRequest(
        method: 'GRPC',
        url: _uriOf(method),
        source: 'grpc',
        headers: options.metadata.entries,
        body: request.toString(),
      );
      if (call != null) {
        unawaited(
          response.then(
            (value) {
              try {
                call
                  ..headers(status: 200, statusText: 'OK')
                  ..complete(body: value.toString(), status: 200);
              } catch (_) {}
            },
            onError: (Object error, StackTrace _) {
              try {
                if (error is GrpcError) {
                  call.fail('gRPC ${error.codeName}: ${error.message ?? error.code}');
                } else {
                  call.fail(error);
                }
              } catch (_) {}
            },
          ),
        );
      }
    } catch (_) {}
    return response;
  }

  @override
  ResponseStream<R> interceptStreaming<Q, R>(
    ClientMethod<Q, R> method,
    Stream<Q> requests,
    CallOptions options,
    ClientStreamingInvoker<Q, R> invoker,
  ) {
    if (!LogSpyIntegration.isActive) {
      return invoker(method, requests, options);
    }
    LogSpyNetworkCall? call;
    try {
      call = LogSpyIntegration.startRequest(
        method: 'GRPC',
        url: _uriOf(method),
        source: 'grpc',
        headers: options.metadata.entries,
        body: '(stream)',
      );
    } catch (_) {}

    final response = invoker(method, requests, options);
    if (call != null) {
      unawaited(
        response.trailers.then(
          (_) {
            try {
              call
                ?..headers(status: 200, statusText: 'OK')
                ..complete(body: '(stream closed)', status: 200);
            } catch (_) {}
          },
          onError: (Object error, StackTrace _) {
            try {
              if (error is GrpcError) {
                call?.fail('gRPC ${error.codeName}: ${error.message ?? error.code}');
              } else {
                call?.fail(error);
              }
            } catch (_) {}
          },
        ),
      );
    }
    return response;
  }
}
