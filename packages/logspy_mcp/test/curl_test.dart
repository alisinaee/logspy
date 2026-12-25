import 'package:logspy_mcp/src/format.dart';
import 'package:logspy_mcp/src/views.dart';
import 'package:test/test.dart';

String _curl(Object? payload, {String? type, String method = 'POST'}) =>
    curlFor({
      'method': method,
      'url': 'https://api.test/upload',
      'requestHeader': [
        if (type != null) ['content-type', type],
      ],
      'requestPayload': payload,
      if (payload is String) 'postData': payload,
    });

void main() {
  test('what the device did not keep is a comment and not data', () {
    for (final (note, type) in [
      ('(stream)', null),
      ('(binary, 3 B)', 'application/zip'),
      ('(image, 600.0 KB)', 'image/png'),
      ('(text, 3145728 chars, over the limit)', 'text/plain'),
      ('(text, 3.0 MB, over the limit)', 'text/plain'),
      ('(json, 3145728 chars, over the limit)', 'application/json'),
      ('(body over the 2048 KB limit)', null),
      ('data:image/png;base64,AQID', 'image/png'),
    ]) {
      final curl = _curl(note, type: type);
      expect(curl, startsWith('# Request body not captured: '), reason: note);
      expect(curl, isNot(contains('--data-raw')), reason: note);
    }
    expect(
      _curl('(stream) of words', type: 'text/plain'),
      contains("--data-raw '(stream) of words'"),
    );
  });

  test('a form is sent as a form', () {
    final curl = _curl([
      ['note', '@home;\nx=1'],
      ['avatar', '(file name="me.png" size=3)'],
      ['blob', '(file size=9)'],
    ], type: 'multipart/form-data');
    expect(curl, startsWith('# File not captured: blob.\ncurl -X POST'));
    expect(curl, contains("--form-string 'note=@home;\nx=1'"));
    expect(curl, contains("--form 'avatar=@me.png'"));
    expect(curl, isNot(contains('content-type')));
  });

  test('a HEAD request does not wait for a body', () {
    expect(
      _curl(null, method: 'HEAD'),
      "curl --head 'https://api.test/upload'",
    );
  });

  test('unsafe method is quoted and unsafe form filenames are omitted', () {
    final curl = _curl(
      [
        ['a', '(file name="../../etc/passwd" size=3)'],
        ['b', '(file name="/etc/shadow" size=3)'],
        ['c', '(file name="x.png;type=text/plain" size=3)'],
        ['ok', '(file name="good.png" size=3)'],
      ],
      type: 'multipart/form-data',
      method: 'POST; whoami',
    );
    expect(curl, contains("curl -X 'POST; WHOAMI' 'https://api.test/upload'"));
    expect(curl, contains("--form 'ok=@good.png'"));
    expect(curl, contains('# File not captured: a, b, c.'));
    expect(curl, isNot(contains('passwd')));
    expect(curl, isNot(contains('shadow')));
  });

  test('one file field never names a second file', () {
    final curl = _curl([
      ['a', '(file name="a.png,.env" size=3)'],
      ['x=@/etc/passwd;b', '(file name="b.png" size=3)'],
      ['c\nrm x', '(file size=3)'],
    ], type: 'multipart/form-data');
    expect(curl, contains("--form 'a=@\"a.png,.env\"'"));
    expect(curl, isNot(contains("--form 'x=")));
    expect(
      curl.split('\n').first,
      '# File not captured: x=@/etc/passwd;b, c rm x.',
    );
  });

  test('a body the device cut is not sent and is said to be cut', () {
    final request = <String, Object?>{
      'id': '1',
      'method': 'POST',
      'url': 'https://api.test/x',
      'postData': '{"a":"',
      'requestTruncated': {'kept': 6, 'total': 9000},
      'response': 'abc',
      'responseTruncated': {'kept': 3, 'total': null},
    };
    final curl = curlFor(request);
    expect(curl, startsWith('# body incomplete'));
    expect(curl, isNot(contains('--data-raw')));
    final text = describeRequest(request);
    expect(text, contains('--- Request body (cut: First 6 of 9000 bytes)'));
    expect(text, contains('--- Response body (cut: First 3 bytes)'));
    expect(requestDetailJson(request)['requestTruncated'], {
      'kept': 6,
      'total': 9000,
    });
  });
}
