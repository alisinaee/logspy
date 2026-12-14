import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/format/curl.dart';
import 'package:logspy/src/model/entries.dart';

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

  test('a binary or streamed body becomes a note, not data', () {
    for (final body in ['(binary, 3 B)', '(stream)']) {
      final curl = buildCurl(_entry(body: body));
      expect(curl, isNot(contains('--data-raw')), reason: body);
      expect(curl, contains('# body not captured: $body'));
    }
  });

  test('no body means no data flag', () {
    expect(buildCurl(_entry(method: 'GET')), isNot(contains('--data-raw')));
    expect(buildCurl(_entry(method: 'GET', body: '')), isNot(contains('--data-raw')));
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
      expect(describeRequest(e), contains('Error: SocketException'));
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
