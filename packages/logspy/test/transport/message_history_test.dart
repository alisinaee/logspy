import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:logspy/src/transport/message_history.dart';

import '../core/remote_harness.dart';

Map<String, Object?> _message(String id, [String text = '']) => {'id': id, 'text': text};

List<Object?> _ids(LogSpyMessageHistory history) => [for (final m in history.messages) m['id']];

void main() {
  group('a late request for the history', () {
    test('gets the page step and the error first, then the newest plain lines', () async {
      final r = Remote(activate: false);
      r.runtime.emitRoute(
        LogSpyRouteEntry(
          time: DateTime.fromMillisecondsSinceEpoch(1),
          operation: 'push',
          kind: 'page',
          name: 'Cart',
        ),
      );
      r.runtime.emitLog(level: LogSpyLevel.error, parts: ['boom'], source: LogSpySource.print);
      for (var i = 0; i < 6000; i++) {
        r.runtime.emitLog(level: LogSpyLevel.log, parts: ['line $i'], source: LogSpySource.print);
      }

      r.connect();
      await pumpEventQueue();
      r.join();
      r.send('debugger-online', {'latestId': ''});
      await pumpEventQueue();

      final texts = r.replyTexts;
      expect(texts, hasLength(5002));
      expect(texts[0], startsWith('[ROUTE]\x1fpush\x1fpage\x1fCart'));
      expect(texts[1], 'boom');
      expect(texts.sublist(2), [for (var i = 1000; i < 6000; i++) 'line $i']);
      r.runtime.socket.stop();
    });
  });

  group('LogSpyMessageHistory', () {
    test('below the limit every message comes back in order', () {
      final history = LogSpyMessageHistory(limit: 10);
      for (var i = 0; i < 10; i++) {
        history.add(_message('$i'), important: i.isOdd);
      }
      expect(history.length, 10);
      expect(_ids(history), [for (var i = 0; i < 10; i++) '$i']);
    });

    test('keeps only the important ones that left the main queue', () {
      final history = LogSpyMessageHistory(limit: 2)
        ..add(_message('a'), important: true)
        ..add(_message('b'))
        ..add(_message('c'), important: true)
        ..add(_message('d'))
        ..add(_message('e'));
      expect(_ids(history), ['a', 'c', 'd', 'e']);
    });

    test('keeps 500 important messages, the oldest going first', () {
      final history = LogSpyMessageHistory(limit: 1);
      for (var i = 0; i < 700; i++) {
        history.add(_message('$i'), important: true);
      }
      expect(history.length, LogSpyMessageHistory.importantLimit + 1);
      expect(_ids(history), [for (var i = 199; i < 700; i++) '$i']);
    });

    test('keeps about 4 MB of important messages', () {
      final history = LogSpyMessageHistory(limit: 1);
      final big = 'x' * (1024 * 1024);
      for (var i = 0; i < 8; i++) {
        history.add(_message('$i', big), important: true);
      }
      history.add(_message('last'));
      expect(_ids(history), ['5', '6', '7', 'last']);
    });

    test('one larger than 4 MB does not push the other important ones out', () {
      final history = LogSpyMessageHistory(limit: 1)
        ..add(_message('a'), important: true)
        ..add(_message('huge', 'x' * (5 * 1024 * 1024)), important: true)
        ..add(_message('b'));
      expect(_ids(history), ['a', 'b']);
    });

    test('rewrite changes both queues and counts sizes again', () {
      final history = LogSpyMessageHistory(limit: 1)
        ..add(_message('a', 'token=abc'), important: true)
        ..add(_message('b', 'token=abc'));
      Object? hide(Object? frame) => {
            ...frame! as Map<String, Object?>,
            'text': (frame as Map)['text'].toString().replaceAll('abc', '***'),
          };
      history.rewrite(hide);
      expect([for (final m in history.messages) m['text']], ['token=***', 'token=***']);

      // Sizes are counted again: text that grew past 4 MB is trimmed.
      history
        ..add(_message('c'))
        ..add(_message('d'), important: true)
        ..add(_message('e'));
      expect(_ids(history), ['a', 'd', 'e']);
      history.rewrite((m) => {...m! as Map<String, Object?>, 'text': 'x' * (3 * 1024 * 1024)});
      expect(_ids(history), ['d', 'e']);
    });
  });
}
