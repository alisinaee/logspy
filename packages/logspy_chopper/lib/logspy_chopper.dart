/// Read-only Chopper interceptor for LOGSPY.
///
/// ```dart
/// final chopper = ChopperClient(
///   interceptors: [LogSpyChopperInterceptor()],
/// );
/// ```
library;

import 'dart:async';

import 'package:chopper/chopper.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:logspy/integration.dart';

/// Records every Chopper request and response in LOGSPY without modifying it.
class LogSpyChopperInterceptor implements Interceptor {
  /// Creates a [LogSpyChopperInterceptor].
  const LogSpyChopperInterceptor();

  @override
  FutureOr<Response<BodyType>> intercept<BodyType>(Chain<BodyType> chain) async {
    if (!LogSpyIntegration.isActive) return chain.proceed(chain.request);

    final req = chain.request;
    LogSpyNetworkCall? call;
    try {
      call = LogSpyIntegration.startRequest(
        method: req.method,
        url: req.uri,
        source: 'chopper',
        headers: req.headers.entries,
        body: req.body,
        claimIo: !kIsWeb,
      );
    } catch (_) {}

    if (call == null) return chain.proceed(req);

    try {
      final response = await chain.proceed(req);
      try {
        call
          ..headers(
            status: response.statusCode,
            statusText: response.base.reasonPhrase,
            headers: response.headers.entries,
          )
          ..complete(
            body: response.isSuccessful ? response.body : response.error ?? response.bodyString,
            status: response.statusCode,
          );
      } catch (_) {}
      return response;
    } catch (error) {
      try {
        call.fail(error);
      } catch (_) {}
      rethrow;
    }
  }
}
