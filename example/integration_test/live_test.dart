// Drives the example app with LOGSPY on and checks, from the server side,
// that console lines, errors, requests and routes arrive.
//
//   cd example
//   flutter test integration_test -d macos \
//     --dart-define=LOGSPY_ENABLED=true --dart-define=LOGSPY_SERVER=localhost:6752 \
//     --dart-define=LOGSPY_PROJECT=logspy-e2e
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy_example/main.dart' as app;

const server = String.fromEnvironment('LOGSPY_SERVER');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the panel side sees what the app does', (tester) async {
    expect(LogSpy.isEnabled, isFalse, reason: 'not started yet');
    unawaited(Future(app.main));
    // Wait for both the socket and the room link (a remembered room exposes
    // its link once the server accepts it; a new room sets its link right
    // before the socket finishes connecting).
    await _pumpUntil(tester, () {
      final online = LogSpy.connection.value == LogSpyConnection.online;
      return online && LogSpy.debugLink != null;
    });
    expect(LogSpy.connection.value, LogSpyConnection.online);
    // The panel routes by hash, so the query is inside the fragment.
    final address = Uri.parse(Uri.parse(LogSpy.debugLink!).fragment).queryParameters['address']!;

    // Join as the panel before acting, so live frames arrive too.
    final panel = await _Panel.join(address);

    // Switch to the Lab tab where the raw SDK capture triggers live.
    await tester.tap(find.text('Lab'));
    await tester.pumpAndSettle();

    Future<void> tap(String label) async {
      await tester.scrollUntilVisible(find.text(label), 200);
      await tester.tap(find.text(label));
      await tester.pump(const Duration(milliseconds: 300));
    }

    await tap('print and debugPrint');
    await tap('LogSpy.log with data');
    await tap('Talker logs');
    // Tap in list order: scrollUntilVisible only scrolls down, so on a short
    // screen a button above the viewport would never be found.
    await tap('Dio GET and 404');
    await tap('http POST');
    await tap('Flutter error');
    // LOGSPY passes Flutter errors on to the previous handler, here the test
    // framework's, so the deliberate error arrives there too. Take it.
    expect(tester.takeException(), isNotNull, reason: 'the error still reaches the old handler');
    await tap('Open page');
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    // print() from a tap runs in the test's zone here (the test made the
    // binding), so the plain print line is not expected; debugPrint is.
    await _pumpUntil(tester, () => panel.consoleText.contains('debugPrint line'));
    await _pumpUntil(
      tester,
      () => panel.network.values.where((r) => r['readyState'] == 4).length >= 3,
      timeout: const Duration(seconds: 30),
    );

    final console = panel.consoleText;
    expect('debugPrint line'.allMatches(console), hasLength(1), reason: 'debugPrint once');
    expect('Talker info'.allMatches(console), hasLength(1), reason: 'Talker once');
    expect(console, contains('Cart updated'));
    expect(console, contains('A widget failed (example)'));
    expect(console, contains('[ROUTE]\u001fpush'));
    expect(panel.clientInfo?['sdk'], 'logspy');

    final requests = panel.network.values.toList();
    String urlOf(Map<String, Object?> r) => r['url']! as String;
    final todo = requests.where((r) => urlOf(r).endsWith('/todos/1')).toList();
    expect(todo, hasLength(1), reason: 'Dio request recorded once, not again by dart:io');
    expect(todo.single['status'], 200);
    expect(requests.where((r) => urlOf(r).endsWith('/does-not-exist')).single['status'], 404);
    final post = requests.where((r) => urlOf(r).endsWith('/posts')).single;
    expect(post['status'], 201);
    final headers = (post['requestHeader']! as List).cast<List<Object?>>();
    expect(headers.firstWhere((h) => '${h[0]}'.toLowerCase() == 'authorization')[1], '<redacted>');

    await panel.close();
  }, timeout: const Timeout(Duration(minutes: 2)));
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() done, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final end = DateTime.now().add(timeout);
  while (!done()) {
    if (DateTime.now().isAfter(end)) throw TimeoutException('condition not met');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
  }
}

class _Panel {
  _Panel(this._socket);

  final WebSocket _socket;
  final List<Map<String, Object?>> console = [];
  final Map<String, Map<String, Object?>> network = {};
  Map<String, Object?>? clientInfo;
  Map<String, Object?>? _self;

  String get consoleText => console
      .expand((c) => (c['logs']! as List).cast<Map<String, Object?>>())
      .map((atom) => '${atom['value']}')
      .join('\n');

  static Future<_Panel> join(String address) async {
    // Closed by close().
    // ignore: close_sinks
    final socket = await WebSocket.connect(
      'ws://$server/api/v1/ws/room/join?address=$address&name=e2e&userId=Debugger&forceCreate=false',
    );
    final panel = _Panel(socket);
    socket.listen(panel._onFrame);
    return panel;
  }

  void _onFrame(Object? raw) {
    final frame = jsonDecode(raw! as String) as Map<String, Object?>;
    final content = frame['content'];
    if (content is! Map) return;
    if (frame['type'] == 'connect') {
      _self = (content['selfConnection']! as Map).cast<String, Object?>();
      final client =
          (content['roomConnections']! as List)
              .cast<Map<String, Object?>>()
              .where((c) => c['userId'] == 'Client')
              .firstOrNull;
      if (client != null) {
        _socket.add(
          jsonEncode({
            'type': 'message',
            'content': {
              'data': {
                'type': 'debugger-online',
                'data': {'latestId': ''},
              },
              'from': _self,
              'to': client,
            },
          }),
        );
      }
      return;
    }
    if (frame['type'] != 'broadcast' && frame['type'] != 'message') return;
    final message = (content['data']! as Map).cast<String, Object?>();
    final data = message['data'];
    if (data is! Map) return;
    final map = data.cast<String, Object?>();
    switch (message['type']) {
      case 'console':
        if (!console.any((c) => c['id'] != null && c['id'] == map['id'])) console.add(map);
      case 'network':
        network[map['id']! as String] = map;
      case 'client-info':
        clientInfo = map;
    }
  }

  Future<void> close() => _socket.close();
}
