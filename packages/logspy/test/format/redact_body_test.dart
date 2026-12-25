import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/format/redact.dart';
import 'package:logspy/src/format/redact_body.dart';

const Set<String> _keys = LogSpyCapture.defaultRedactedBodyKeys;
final Uri _url = Uri.parse('https://a.test/x');

String? _r(String body, {String? type, Set<String> keys = _keys, LogSpyRedactor? redactor}) =>
    redactBody(body, url: _url, keys: keys, contentType: type, redactor: redactor);

void main() {
  test('the default set, without the too common "key"', () {
    expect(_keys, containsAll(['password', 'client_secret', 'id_token', 'token', 'apikey']));
    expect(_keys, isNot(contains('key')));
    expect(LogSpyCapture.defaultRedactedQueryParams, _keys);
    expect(_r('{"key":"v"}'), '{"key":"v"}');
  });

  test('JSON at any depth, any case, any value type', () {
    expect(
      _r('{"a":[{"Password":"s1","n":{"TOKEN":12,"secret":{"x":["}"]},"pwd":null}}]}'),
      '{"a":[{"Password":"<redacted>","n":{"TOKEN":"<redacted>",'
      '"secret":"<redacted>","pwd":"<redacted>"}}]}',
    );
  });

  test('camelCase, snake_case and kebab-case names are the same', () {
    expect(
      _r('{"refreshToken":"s1","access-token":"s2","IDToken":"s3","api_Key":"s4","tokens":3}'),
      '{"refreshToken":"<redacted>","access-token":"<redacted>","IDToken":"<redacted>",'
      '"api_Key":"<redacted>","tokens":3}',
    );
    expect(_r('clientSecret=s1&a=2'), 'clientSecret=<redacted>&a=2');
    expect(_r('clientSecret=s1\nnote=2', type: 'multipart/form-data'),
        'clientSecret=<redacted>\nnote=2');
    expect(_r('{"cardNumber":"s","card_number":"s"}', keys: {'CARD-number'}),
        '{"cardNumber":"<redacted>","card_number":"<redacted>"}');
    expect(
      redactUrl(Uri.parse('https://a.test/x?accessToken=s1&page=2#idToken=s2'), _keys).toString(),
      'https://a.test/x?accessToken=%3Credacted%3E&page=2#idToken=%3Credacted%3E',
    );
    expect(
      redactUrlsInText('see https://a.test/x?page=2&accessToken=s1 or ;api-key=s2', _keys),
      'see https://a.test/x?page=2&accessToken=<redacted> or ;api-key=<redacted>',
    );
  });

  test('numbers, order and spacing are not touched', () {
    const body = '{ "z": 1.0, "password" : "p\\"w\\\\", "big": 12345678901234567890, "a":1e400 }';
    expect(
      _r(body),
      '{ "z": 1.0, "password" : "<redacted>", "big": 12345678901234567890, "a":1e400 }',
    );
  });

  test('nothing matched keeps the very same string', () {
    for (final body in ['{"a":1}', '{"note":"the password is safe"}', 'a=1&b=2', '<p>pwd</p>']) {
      expect(_r(body), same(body));
    }
  });

  test('a key spelled with escapes is found', () {
    expect(_r(r'{"pass\u0077ord":"s"}'), r'{"pass\u0077ord":"<redacted>"}');
  });

  test('broken and cut-off JSON leaks nothing', () {
    expect(_r('{"password":"SECRET'), '{"password":"<redacted>"');
    expect(_r('{"secret":{"a":"SECRET"'), '{"secret":"<redacted>"');
    expect(_r('[{"token":SECRET,,'), '[{"token":"<redacted>",,');
    for (final body in ['{', '"', '{"password"', '{"password":', '{"password":}', '\\"\\']) {
      expect(() => _r(body), returnsNormally, reason: body);
    }
  });

  test('form bodies, with encoded names', () {
    expect(
      _r('user=a&password=SECRET&client%5Fsecret=SECRET',
          type: 'application/x-www-form-urlencoded'),
      'user=a&password=<redacted>&client%5Fsecret=<redacted>',
    );
    expect(_r('grant=x&refresh_token=SECRET'), 'grant=x&refresh_token=<redacted>');
  });

  test('a form recorded as JSON is still covered', () {
    expect(_r('{"password":"SECRET"}', type: 'application/x-www-form-urlencoded'),
        '{"password":"<redacted>"}');
    expect(_r('a=1&password=SECRET', type: 'application/json'), 'a=1&password=<redacted>');
  });

  test('every field of a form with line breaks', () {
    const form = 'application/x-www-form-urlencoded';
    expect(_r('user=bob&password=SECRET\n', type: form), 'user=bob&password=<redacted>');
    expect(_r('user=bob&password=SECRET\r\n'), 'user=bob&password=<redacted>');
    expect(_r('a=1&password=SECRET&b=2\nc=3&token=SECRET\nSECRET\nd=4', type: form),
        'a=1&password=<redacted>&b=2\nc=3&token=<redacted>\nd=4');
    expect(_r('a=1&b=2\n', type: form), 'a=1&b=2\n');
    // A line of a multipart field is one value.
    expect(_r('note=a&token=b\nx=1', type: 'multipart/form-data'), 'note=a&token=b\nx=1');
  });

  test('multipart text fields, also with line breaks; file lines stay', () {
    expect(
      _r('user=a\npassword=SECRET\nSECRET more\nnote=hi\ntoken=@t.txt (3 bytes)',
          type: 'multipart/form-data; boundary=x'),
      'user=a\npassword=<redacted>\nnote=hi\ntoken=@t.txt (3 bytes)',
    );
    expect(_r('a=1\npassword=SECRET'), 'a=1\npassword=<redacted>');
  });

  test('a raw multipart body', () {
    const body = '--b\r\ncontent-disposition: form-data; name="password"\r\n\r\n'
        'SECRET\r\nSECRET\r\n--b\r\ncontent-disposition: form-data; name="a"\r\n\r\n1\r\n--b--';
    final out = _r(body, type: 'multipart/form-data; boundary=b')!;
    expect(out, isNot(contains('SECRET')));
    expect(out, body.replaceFirst('SECRET\r\nSECRET', '<redacted>'));
  });

  test('socket.io framing is still JSON', () {
    expect(_r('42["auth",{"token":"SECRET"}]'), '42["auth",{"token":"<redacted>"}]');
  });

  test('other text is left as it is', () {
    const xml = '<password>x</password>';
    expect(_r(xml, type: 'application/xml'), xml);
  });

  test('an empty set turns it off', () {
    const body = '{"password":"x"}';
    expect(_r(body, keys: {}), same(body));
  });

  test('the hook runs last, null keeps the text, a throw hides it', () {
    expect(_r('{"pwd":"x"}', redactor: (body, url) => '${url.host} $body'),
        'a.test {"pwd":"<redacted>"}');
    expect(_r('plain', redactor: (_, __) => null), 'plain');
    expect(_r('SECRET', redactor: (_, __) => throw StateError('SECRET')), '<redacted>');
  });

  test('a 5 MB JSON body is handled quickly', () {
    final rows = [
      for (var i = 0; i < 40000; i++) {'id': i, 'name': 'row $i ${'x' * 90}'},
    ];
    final plain = jsonEncode(rows);
    final secret = jsonEncode([
      ...rows,
      {'password': 'SECRET'},
    ]);
    expect(plain.length, greaterThan(4 * 1000 * 1000));
    final watch = Stopwatch()..start();
    expect(_r(plain), same(plain));
    expect(_r(secret), isNot(contains('SECRET')));
    expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
  });

  test('URL query, fragment and user info', () {
    final url = redactUrl(
      Uri.parse(
          'https://u:SECRET@a.test/p?Access_Token=SECRET&page=2&key=k#id_token=SECRET&state=s'),
      _keys,
    );
    expect('$url', isNot(contains('SECRET')));
    expect(url.queryParameters['Access_Token'], '<redacted>');
    expect(url.queryParameters['page'], '2');
    expect(url.queryParameters['key'], 'k');
    final clean = Uri.parse('https://a.test/p?page=2&q=a%20b');
    expect(redactUrl(clean, _keys), same(clean));
    final secret = Uri.parse('https://a.test/p?token=x');
    expect(redactUrl(secret, {}), same(secret));
  });

  test('URLs quoted in headers and errors', () {
    final out = redactHeaders(
      const [
        MapEntry('Referer', 'https://a.test/?token=SECRET&a=1'),
        MapEntry('Location', '/cb#access_token=SECRET'),
        MapEntry('X-Other', 'a=b'),
      ],
      LogSpyCapture.defaultRedactedHeaders,
      queryParams: _keys,
    );
    expect(out.map((h) => h.value), [
      'https://a.test/?token=<redacted>&a=1',
      '/cb#access_token=<redacted>',
      'a=b',
    ]);
    expect(redactUrlsInText('failed: uri=https://a.test/x?pwd=SECRET, errno 1', _keys),
        'failed: uri=https://a.test/x?pwd=<redacted>, errno 1');
    expect(redactUrlsInText('failed: https://alice:SECRET@a.test/x', const {}),
        'failed: https://alice:<redacted>@a.test/x');
  });

  test('expanded default secret keys and multipart header variants', () {
    expect(
      _r('{"newPassword":"s1","csrfToken":"s2","jwt":"s3","otp":"1234","cvv":"999","authorization":"Bearer x","sessionId":"s4","safe":"ok"}'),
      '{"newPassword":"<redacted>","csrfToken":"<redacted>","jwt":"<redacted>",'
      '"otp":"<redacted>","cvv":"<redacted>","authorization":"<redacted>",'
      '"sessionId":"<redacted>","safe":"ok"}',
    );
    const multipartWithParam =
        '--b\r\nContent-Disposition: form-data; name="password"; charset=utf-8\r\n\r\n'
        'SECRET\r\n--b\r\n'
        'Content-Disposition: form-data; filename="doc.txt"; name="secret"\r\n\r\n'
        'FILE_BYTES\r\n--b--';
    final out = _r(multipartWithParam, type: 'multipart/form-data; boundary=b')!;
    expect(out, isNot(contains('SECRET')));
    expect(out, contains('<redacted>'));
    expect(out, contains('FILE_BYTES'));
  });

  test('redactUrl still hides userinfo password when names is empty', () {
    final url = redactUrl(Uri.parse('https://alice:SECRET@a.test/p?token=keep'), const {});
    expect('$url', isNot(contains('SECRET')));
    expect(url.userInfo, 'alice:%3Credacted%3E');
    expect(url.queryParameters['token'], 'keep');
  });
}
