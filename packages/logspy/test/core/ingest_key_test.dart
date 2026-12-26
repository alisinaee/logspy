import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logspy/logspy.dart';

void main() {
  test('LogSpyConfig.copyWith sets ingestKey', () {
    const base = LogSpyConfig(enabled: true, server: 'localhost:6752');
    expect(base.ingestKey, isNull);
    final updated = base.copyWith(ingestKey: 'proj-key');
    expect(updated.ingestKey, 'proj-key');
  });

  test('x-logspy-key is redacted by default', () {
    expect(LogSpyCapture.defaultRedactedHeaders, contains('x-logspy-key'));
  });

  test('LogSpyRemoteSettings.fetch attaches X-LogSpy-Key when provided', () async {
    String? seenKey;
    final client = MockClient((request) async {
      seenKey = request.headers['X-LogSpy-Key'];
      return http.Response(
        jsonEncode({
          'success': true,
          'data': {'version': 1, 'settings': {}},
        }),
        200,
      );
    });

    await LogSpyRemoteSettings.fetch(
      client,
      Uri.parse('http://localhost:6752/api/v1/settings?project=shop'),
      ingestKey: 'secret-ingest-key',
    );
    expect(seenKey, 'secret-ingest-key');
  });
}
