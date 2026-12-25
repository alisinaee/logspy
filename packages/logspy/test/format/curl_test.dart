import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/capture/network/recorder.dart';
import 'package:logspy/src/format/curl.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:logspy/src/model/form_field.dart';

LogSpyNetworkEntry _entry({
  String method = 'POST',
  String url = 'https://api.example.com/v1/items?a=1',
  List<MapEntry<String, String>> headers = const [],
  String? body,
}) =>
    LogSpyNetworkEntry(
      id: '1',
      method: method,
      url: Uri.parse(url),
      startTime: DateTime(2024),
      source: 'io',
      requestHeaders: [...headers],
      requestBody: body,
    );

void main() {
  test('shellQuote handles single quotes', () {
    expect(shellQuote('plain'), "'plain'");
    expect(shellQuote("it's"), r"'it'\''s'");
    expect(shellQuote(''), "''");
  });

  test('buildCurl has method, url, headers and body', () {
    final curl = buildCurl(_entry(
      headers: const [MapEntry('Content-Type', 'application/json'), MapEntry('X-A', "it's")],
      body: '{"a":1}',
    ));
    expect(curl, startsWith("curl -X POST 'https://api.example.com/v1/items?a=1'"));
    expect(curl, contains("-H 'Content-Type: application/json'"));
    expect(curl, contains(r"-H 'X-A: it'\''s'"));
    expect(curl, contains("--data-raw '{\"a\":1}'"));
    expect(curl.contains('\n#'), isFalse);
  });

  test('skips content-length, host and connection headers', () {
    final curl = buildCurl(_entry(headers: const [
      MapEntry('Content-Length', '3'),
      MapEntry('Host', 'x'),
      MapEntry('Connection', 'keep-alive'),
      MapEntry('Accept', '*/*'),
    ]));
    expect(curl, isNot(contains('Content-Length')));
    expect(curl, isNot(contains('Host')));
    expect(curl, isNot(contains('Connection')));
    expect(curl, contains('Accept'));
  });

  test('redacted headers stay redacted', () {
    final curl = buildCurl(_entry(headers: const [MapEntry('Authorization', '<redacted>')]));
    expect(curl, contains('Authorization: <redacted>'));
  });

  test('what LOGSPY did not keep becomes a comment, not data', () {
    final big = List.filled(600 * 1024, 65);
    for (final (body, type) in [
      ('(stream)', null),
      ('(body over the 2048 KB limit)', null),
      (NetworkRecorder.describeBytes([1, 2, 3], contentType: 'application/zip', max: 9), null),
      (NetworkRecorder.describeBytes(big, contentType: 'image/png', max: 9), 'image/png'),
      (NetworkRecorder.describeBytes(big, contentType: 'text/plain', max: 9), 'text/plain'),
      (NetworkRecorder.describeBody('x' * 10, max: 9), 'text/plain'),
      (NetworkRecorder.describeBody({'a': 'x' * 10}, max: 9), 'application/json'),
    ]) {
      final curl = buildCurl(_entry(
        headers: [if (type != null) MapEntry('Content-Type', type)],
        body: body,
      ));
      expect(curl, isNot(contains('--data-raw')), reason: body);
      expect(curl, contains('\n# body not captured: $body'));
    }
  });

  test('an image is data only when the app sent it as text', () {
    String curl(String type) => buildCurl(_entry(
          headers: [MapEntry('Content-Type', type)],
          body: 'data:image/png;base64,AQID',
        ));
    expect(curl('image/png'), endsWith('\n# body not captured: (image/png)'));
    expect(curl('text/plain'), contains("--data-raw 'data:image/png;base64,AQID'"));
  });

  test('a form is sent as a form', () {
    final curl = buildCurl(_entry(
      headers: const [MapEntry('Content-Type', 'multipart/form-data'), MapEntry('X-A', 'b')],
      body: 'text for people',
    )..requestForm = const [
        LogSpyFormField('note', '@home;\nx=1'),
        LogSpyFormField.file('avatar', 'me.png', 3),
        LogSpyFormField.file('blob', '', 9),
      ]);
    expect(
      curl,
      "curl -X POST 'https://api.example.com/v1/items?a=1' \\\n"
      "  -H 'X-A: b' \\\n"
      "  --form-string 'note=@home;\nx=1' \\\n"
      "  --form 'avatar=@me.png'\n"
      '# file not captured: blob',
    );
  });

  test('a HEAD request does not wait for a body', () {
    expect(
      buildCurl(_entry(method: 'HEAD')),
      "curl --head 'https://api.example.com/v1/items?a=1'",
    );
  });

  test('no body means no data flag', () {
    expect(buildCurl(_entry(method: 'GET')), isNot(contains('--data-raw')));
    expect(buildCurl(_entry(method: 'GET', body: '')), isNot(contains('--data-raw')));
  });

  test('unsafe method is shell-quoted and unsafe form filenames are not emitted', () {
    final curl = buildCurl(_entry(
      method: 'POST; id',
      headers: const [MapEntry('Content-Type', 'multipart/form-data')],
    )..requestForm = const [
        LogSpyFormField.file('traversal', '../../etc/passwd', 12),
        LogSpyFormField.file('absolute', '/etc/shadow', 12),
        LogSpyFormField.file('semi', 'a.png;type=text/plain', 12),
        LogSpyFormField.file('ok', 'photo.jpg', 12),
      ]);
    expect(curl, startsWith("curl -X 'POST; id' 'https://api.example.com/v1/items?a=1'"));
    expect(curl, contains("--form 'ok=@photo.jpg'"));
    expect(curl, isNot(contains('passwd')));
    expect(curl, isNot(contains('shadow')));
    expect(curl, isNot(contains('type=text/plain')));
    expect(
        curl,
        contains(
            '# file not captured: traversal; file not captured: absolute; file not captured: semi'));
  });

  test('one file field never names a second file', () {
    final curl = buildCurl(_entry(
      method: 'POST',
      headers: const [MapEntry('Content-Type', 'multipart/form-data')],
    )..requestForm = const [
        LogSpyFormField.file('a', 'a.png,.env', 12),
        LogSpyFormField.file('b', 'Invoice, "March".pdf', 12),
        LogSpyFormField.file('x=@/etc/passwd;b', 'b.png', 12),
        LogSpyFormField.file('c\nrm x', '', 12),
      ]);
    expect(curl, contains("--form 'a=@\"a.png,.env\"'"));
    expect(curl, contains(r'''--form 'b=@"Invoice, \"March\".pdf"' '''.trim()));
    expect(curl, isNot(contains("--form 'x=")));
    expect(
        curl.split('\n').last, '# file not captured: x=@/etc/passwd;b; file not captured: c rm x');
  });

  group('describeRequest', () {
    test('a finished request lists everything', () {
      final e = _entry(
        headers: const [MapEntry('Accept', 'a/b')],
        body: 'req-body',
      )
        ..status = 200
        ..statusText = 'OK'
        ..responseHeaders = const [MapEntry('Content-Type', 'text/plain')]
        ..responseBody = 'resp-body'
        ..readyState = 4
        ..endTime = DateTime(2024).add(const Duration(milliseconds: 250));
      final text = describeRequest(e);
      expect(text,
          startsWith('POST https://api.example.com/v1/items?a=1\nStatus: 200 OK\nTime: 250 ms'));
      expect(text, contains('Request headers:\n  Accept: a/b'));
      expect(text, contains('Request body:\nreq-body'));
      expect(text, contains('Response headers:\n  Content-Type: text/plain'));
      expect(text, contains('Response body:\nresp-body'));
      expect(text.endsWith('\n'), isFalse);
    });

    test('a failure shows the error', () {
      final e = _entry()
        ..error = 'SocketException'
        ..readyState = 4;
      expect(
        describeRequest(e),
        'POST https://api.example.com/v1/items?a=1\nStatus: Failed\n\nError: SocketException',
      );
    });

    test('a response that broke off tells both: the failure and the answer', () {
      final e = _entry()
        ..status = 200
        ..statusText = 'OK'
        ..error = 'Connection closed'
        ..responseReason = 'Connection closed'
        ..readyState = 4;
      final text = describeRequest(e);
      expect(text, contains('Status: Failed after 200 OK\n'));
      expect('Connection closed'.allMatches(text), hasLength(1));
    });

    test('image data urls are left out and reasons are shown', () {
      final image = _entry()..responseBody = 'data:image/png;base64,AAAA';
      expect(describeRequest(image), isNot(contains('data:image')));
      final big = _entry()
        ..responseBody = ''
        ..responseReason = 'Exceed maximum limit';
      expect(describeRequest(big), contains('Response body: Exceed maximum limit'));
    });
  });
}
