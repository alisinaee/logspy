import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(LogSpyRuntime.reset);

  test('LogSpyHttpClient returns mocked response only when allowNetworkMock is true', () async {
    SharedPreferences.setMockInitialValues({});
    final inner = MockClient((req) async => http.Response('real', 200));

    final off = LogSpyRuntime.forTest(
      const LogSpyConfig(enabled: true, server: 'localhost:1', allowNetworkMock: false),
      activate: true,
    );
    off.mocks.add(const LogSpyMockRule(
      id: 'm1',
      urlContains: '/checkout',
      statusCode: 503,
      body: 'maintenance',
    ));
    final client = LogSpyHttpClient(inner);
    final resOff = await client.get(Uri.parse('https://api.example.com/checkout'));
    expect(resOff.body, 'real');

    LogSpyRuntime.reset();
    final on = LogSpyRuntime.forTest(
      const LogSpyConfig(enabled: true, server: 'localhost:1', allowNetworkMock: true),
      activate: true,
    );
    on.mocks.add(const LogSpyMockRule(
      id: 'm1',
      urlContains: '/checkout',
      statusCode: 503,
      body: 'maintenance',
    ));
    final resOn = await client.get(Uri.parse('https://api.example.com/checkout'));
    expect(resOn.statusCode, 503);
    expect(resOn.body, 'maintenance');
  });

  test('LogSpyHttpClient simulates network errors when error is set', () async {
    SharedPreferences.setMockInitialValues({});
    final inner = MockClient((req) async => http.Response('real', 200));
    final on = LogSpyRuntime.forTest(
      const LogSpyConfig(enabled: true, server: 'localhost:1', allowNetworkMock: true),
      activate: true,
    );
    on.mocks.add(const LogSpyMockRule(
      id: 'err1',
      urlContains: '/timeout',
      error: 'Simulated timeout',
    ));
    final client = LogSpyHttpClient(inner);
    await expectLater(
      client.get(Uri.parse('https://api.example.com/timeout')),
      throwsA(isA<http.ClientException>()),
    );
  });
}
