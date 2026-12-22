/// Dio interceptor for LOGSPY.
///
/// Add [LogSpyDioInterceptor] last, so it sees the request the way it leaves
/// your app:
///
/// ```dart
/// dio.interceptors.add(LogSpyDioInterceptor());
/// ```
///
/// The interceptor only reads. It never changes, resolves or rejects a request
/// or response, and it does nothing when LOGSPY is off.
library;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:logspy/integration.dart';

const String _callKey = '_logspy_call';

/// Shows every Dio request in LOGSPY.
///
/// Read-only. Works next to other interceptors such as `talker_dio_logger` or
/// a retry interceptor; each retry attempt is its own row.
class LogSpyDioInterceptor extends Interceptor {
  /// Creates the interceptor.
  LogSpyDioInterceptor();

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    try {
      if (LogSpyIntegration.isActive) {
        // A retry interceptor may send the same options again before this
        // one hears how the first attempt ended.
        _callOf(options)?.fail('Sent again by another interceptor');
        final call = LogSpyIntegration.startRequest(
          method: options.method,
          url: options.uri,
          source: 'dio',
          headers: _headers(options.headers),
          body: _requestBody(options.data),
          claimIo: !kIsWeb,
        );
        if (call != null) options.extra[_callKey] = call;
      }
    } catch (_) {
      // Recording must never break a request.
    }
    handler.next(options);
  }

  @override
  void onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) {
    try {
      _finish(response.requestOptions, response);
    } catch (_) {
      // Recording must never break a response.
    }
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    try {
      final response = err.response;
      if (response != null) {
        _finish(err.requestOptions, response);
      } else {
        final call = _callOf(err.requestOptions);
        call?.fail(err.message ?? err.type.name);
      }
    } catch (_) {
      // Recording must never break an error.
    }
    handler.next(err);
  }

  LogSpyNetworkCall? _callOf(RequestOptions options) {
    final call = options.extra[_callKey];
    return call is LogSpyNetworkCall ? call : null;
  }

  void _finish(RequestOptions options, Response<dynamic> response) {
    final call = _callOf(options);
    if (call == null) return;
    final headers = _responseHeaders(response.headers);
    final status = response.statusCode ?? 0;
    call.headers(
      status: status,
      statusText: response.statusMessage,
      headers: headers,
    );
    call.complete(body: _responseBody(options, response.data), status: status);
  }

  static List<MapEntry<String, String>> _headers(Map<String, dynamic> map) {
    final out = <MapEntry<String, String>>[];
    map.forEach((key, Object? value) {
      if (value == null) return;
      out.add(MapEntry(key, _join(value)));
    });
    return out;
  }

  static String _join(Object value) => value is Iterable ? value.join(', ') : value.toString();

  static List<MapEntry<String, String>> _responseHeaders(Headers headers) {
    final out = <MapEntry<String, String>>[];
    headers.map.forEach((key, values) {
      out.add(MapEntry(key, values.join(', ')));
    });
    return out;
  }

  static Object? _requestBody(Object? data) {
    if (data == null) return null;
    if (data is String) return data;
    if (data is FormData) return _describeForm(data);
    if (data is List<int>) return data;
    if (data is Stream) return '(stream)';
    if (data is Map || data is List) return data;
    return data.toString();
  }

  static String _describeForm(FormData form) {
    final lines = <String>[
      for (final field in form.fields) '${field.key}=${field.value}',
      for (final file in form.files)
        '${file.key}=@${file.value.filename ?? 'file'} '
            '(${file.value.length} bytes)',
    ];
    return lines.join('\n');
  }

  static Object? _responseBody(RequestOptions options, Object? data) {
    if (data == null) return null;
    if (options.responseType == ResponseType.stream || data is ResponseBody) {
      return '(stream)';
    }
    if (data is String) return data;
    if (data is List<int>) return data;
    if (data is Map || data is List) return data;
    return data.toString();
  }
}
