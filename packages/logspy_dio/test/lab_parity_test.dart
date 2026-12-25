/// The LOGSPY Lab's payment-pii request, sent through Dio and this
/// interceptor, against what the Lab says. The inputs and answers come from
/// `packages/logspy_mcp/test/lab_parity.json`.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy_dio/logspy_dio.dart';

typedef _Json = Map<String, Object?>;

const _id = 'payment-pii';

LogSpyCapture _app(_Json? map) => LogSpyCapture(
      network: map?['network'] as bool? ?? true,
      ioHttpClient: map?['ioHttpClient'] as bool? ?? true,
      ignoreUrls: (map?['ignoreUrls'] as List<Object?>?)?.cast<String>() ?? const [],
      redactBodyKeys: (map?['redactBodyKeys'] as List<Object?>?)?.cast<String>().toSet() ??
          LogSpyCapture.defaultRedactedBodyKeys,
      maxBodyBytes: map?['maxBodyBytes'] as int? ?? const LogSpyCapture().maxBodyBytes,
      bodyPreviewBytes: map?['bodyPreviewBytes'] as int? ?? const LogSpyCapture().bodyPreviewBytes,
      urlLimits: (map?['urlLimits'] as Map<Object?, Object?>?)?.cast<String, int>() ?? const {},
    );

int _size(Object? text) => utf8.encode('${text ?? ''}').length;

void main() {
  final golden = jsonDecode(File('../logspy_mcp/test/lab_parity.json').readAsStringSync()) as _Json;
  final scenario = (golden['scenarios']! as _Json)[_id]! as _Json;
  final action = (scenario['actions']! as List<Object?>).single! as _Json;

  tearDown(LogSpyRuntime.reset);

  for (final c in (golden['cases']! as List<Object?>).cast<_Json>()) {
    final expected = (c['results']! as _Json)[_id] as _Json?;
    if (expected == null) continue;
    test('${c['name']}: Dio', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        await request.drain<void>();
        final response = request.response;
        response.headers.removeAll(HttpHeaders.contentTypeHeader);
        (action['responseHeaders']! as _Json)
            .forEach((k, v) => response.headers.set(k, v! as String));
        response.write(action['responseBody']);
        await response.close();
      });
      final runtime = LogSpyRuntime.forTest(
        LogSpyConfig(
          enabled: true,
          server: 'srv:1',
          capture: _app(c['app'] as _Json?),
        ),
        activate: true,
      );
      runtime.applySettings(
        LogSpyRemoteSettings.fromJson({'version': 1, 'settings': c['settings']})!,
      );
      final dio = Dio()
        ..httpClientAdapter = IOHttpClientAdapter(
          createHttpClient: () => HttpClient()
            ..findProxy = ((_) => 'DIRECT')
            ..connectionFactory =
                (_, __, ___) => Socket.startConnect(InternetAddress.loopbackIPv4, server.port),
        )
        ..interceptors.add(LogSpyDioInterceptor());
      await dio.request<dynamic>(
        action['url']! as String,
        data: action['body'],
        options: Options(
          method: action['method']! as String,
          headers: (action['headers']! as _Json),
        ),
      );

      final sent = [
        for (final frame in runtime.socket.history)
          if ((frame['content']! as _Json)['data'] case final _Json m when m['type'] == 'network')
            m['data']! as _Json,
      ];
      final items = (expected['items']! as List<Object?>).single! as List<Object?>;
      final item = items[1]! as _Json;
      expect(sent.isNotEmpty, item['sent']);
      if (sent.isNotEmpty) {
        expect(sent.map((d) => d['id']).toSet(), hasLength(1), reason: 'one row for one request');
        final data = sent.last;
        final cut = data['requestTruncated'] != null ||
            data['responseTruncated'] != null ||
            data['responseReason'] == 'Exceed maximum limit' ||
            RegExp(r'^\(.*over the .*limit\)$').hasMatch('${data['postData']}');
        expect(cut, item['cut'], reason: 'cut');
        expect([_size(data['postData']), _size(data['response'])], item['bytes']);
      }
      // What is absent was hidden or not sent; the SDK's own parity test
      // tells those two apart.
      final wire = jsonEncode([
        for (final d in sent) {...d}..removeWhere((k, _) => k.endsWith('Time') || k == 'id'),
      ]);
      final secrets = expected['secrets']! as _Json;
      for (final secret in (scenario['secrets']! as List<Object?>).cast<_Json>()) {
        expect(
          wire.contains(secret['value']! as String),
          secrets[secret['id']] == 'visible',
          reason: '${secret['id']}',
        );
      }
    });
  }
}
