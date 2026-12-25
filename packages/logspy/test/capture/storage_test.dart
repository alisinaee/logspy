import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/capture/storage.dart';
import 'package:logspy/src/core/config.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<Map<Object?, Object?>> _read(
  Map<String, Object> stored, {
  Set<String> keys = LogSpyCapture.defaultRedactedBodyKeys,
}) async {
  SharedPreferences.setMockInitialValues(stored);
  final data = await readStorage(redactKeys: keys);
  return {
    for (final item in data['data']! as List<Object?>)
      (item! as Map<String, Object?>)['name']: (item as Map<String, Object?>)['value'],
  };
}

void main() {
  setUp(TestWidgetsFlutterBinding.ensureInitialized);

  test('values under a secret name are hidden, in any spelling', () async {
    expect(
      await _read({
        'token': 'abc123',
        'refreshToken': 'def456',
        'API-KEY': 'ghi789',
        'auth.token': 'jkl012',
        'user:42/password': 'mno345',
        'theme': 'dark',
        'launches': 3,
        'tokens_seen': ['a', 'b'],
      }),
      {
        'token': '<redacted>',
        'refreshToken': '<redacted>',
        'API-KEY': '<redacted>',
        'auth.token': '<redacted>',
        'user:42/password': '<redacted>',
        'theme': 'dark',
        'launches': '3',
        'tokens_seen': '[a, b]',
      },
    );
  });

  test('a name that ends in a secret name is hidden too', () async {
    const secret = [
      'user_token',
      'userToken',
      'fcmToken',
      'FCMToken',
      'maps_api_key',
      'MapsAPIKey',
      'resetPassword',
      'oauth2Token',
      'APIKey',
      'user42Token',
      'mapsAPIKey',
      'session jwt',
    ];
    const plain = [
      'tokens_seen',
      'token_expiry',
      'isTokenValid',
      'tokenizer',
      'passwordless',
      'theme'
    ];
    expect(
      await _read({
        for (final name in [...secret, ...plain]) name: 'v'
      }),
      {
        for (final name in secret) name: '<redacted>',
        for (final name in plain) name: 'v',
      },
    );
    expect(await _read({'userPinCode': '1234'}, keys: {'pin_code'}), {'userPinCode': '<redacted>'});
  });

  test('and so are the secrets in stored JSON', () async {
    expect(
      await _read({'session': '{"user":"sara","accessToken":"abc123"}'}),
      {'session': '{"user":"sara","accessToken":"<redacted>"}'},
    );
  });

  test('empty values stay empty, and LOGSPY keeps its own to itself', () async {
    expect(await _read({'token': '', 'logspy.tracking.v1': true}), {'token': ''});
  });

  test('the names can be changed', () async {
    expect(
      await _read({'token': 'abc123', 'pin': '1234'}, keys: {'pin'}),
      {'token': 'abc123', 'pin': '<redacted>'},
    );
    expect(await _read({'token': 'abc123'}, keys: const {}), {'token': 'abc123'});
  });

  test('custom redactor runs on stored values', () async {
    SharedPreferences.setMockInitialValues({'card': '4111222233334444', 'ok': 'hello'});
    final data = await readStorage(
      redactKeys: LogSpyCapture.defaultRedactedBodyKeys,
      redactor: (body, _) => body.replaceAll(RegExp(r'\b\d{16}\b'), '<card>'),
    );
    final map = {
      for (final item in data['data']! as List<Object?>)
        (item! as Map<String, Object?>)['name']: (item as Map<String, Object?>)['value'],
    };
    expect(map, {'card': '<card>', 'ok': 'hello'});
  });
}
