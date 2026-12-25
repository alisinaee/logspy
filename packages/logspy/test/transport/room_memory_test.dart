// fake_async comes with flutter_test but is not a direct dependency.
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/transport/room_memory.dart';

import '../support/memory_room_store.dart';

final DateTime _start = DateTime.utc(2026, 12, 24, 10);

void main() {
  late MemoryRoomStore store;
  late DateTime now;

  setUp(() {
    store = MemoryRoomStore();
    now = _start;
  });

  LogSpyRoomMemory memory({String server = 'http://h:1', bool locked = false}) =>
      LogSpyRoomMemory(store: store, server: server, locked: locked, now: () => now);

  test('recalls the saved room, as often as it is asked', () async {
    await memory().save('room-1');
    expect(await memory().recall(), 'room-1');
    // The record was put back with the time the room was made.
    expect(await memory().recall(), 'room-1');
    expect((jsonDecode(store.text!) as Map)['made'], _start.millisecondsSinceEpoch);
  });

  test('a room is used for 24 hours from when it was made', () async {
    await memory().save('room-1');
    now = _start.add(LogSpyRoomMemory.maxAge - const Duration(seconds: 1));
    expect(await memory().recall(), 'room-1');
    now = _start.add(LogSpyRoomMemory.maxAge + const Duration(seconds: 1));
    expect(await memory().recall(), isNull);
  });

  test('a room made in the future is not used', () async {
    await memory().save('room-1');
    now = _start.subtract(const Duration(seconds: 1));
    expect(await memory().recall(), isNull);
  });

  test('another server or another choice of secret gives nothing', () async {
    await memory().save('room-1');
    final saved = store.text;
    expect(await memory(server: 'http://other:1').recall(), isNull);
    store.text = saved;
    expect(await memory(locked: true).recall(), isNull);
  });

  test('nothing, broken JSON and odd records give nothing', () async {
    for (final text in [
      null,
      '',
      '{',
      '[1]',
      '{}',
      '{"server":"http://h:1","locked":false,"address":"","made":${_start.millisecondsSinceEpoch}}',
      '{"server":"http://h:1","locked":false,"address":"a","made":"now"}',
    ]) {
      store.text = text;
      expect(await memory().recall(), isNull, reason: '$text');
    }
  });

  test('forget leaves nothing to recall', () async {
    await memory().save('room-1');
    await memory().forget();
    expect(store.text, '');
    expect(await memory().recall(), isNull);
  });

  test('a store that throws is no problem', () async {
    store = MemoryRoomStore(broken: true);
    await memory().save('room-1');
    await memory().forget();
    expect(await memory().recall(), isNull);
  });

  test('a store that never answers is given up after 1 s', () {
    fakeAsync((async) {
      store = MemoryRoomStore(hangs: true);
      var answered = false;
      String? address = 'unset';
      memory().recall().then((value) {
        answered = true;
        address = value;
      });
      async.elapse(const Duration(milliseconds: 999));
      expect(answered, isFalse);
      async.elapse(const Duration(milliseconds: 1));
      expect(answered, isTrue);
      expect(address, isNull);
    });
  });

  test('only the server, the choice, the address and the time are stored', () async {
    await memory(locked: true).save('room-1');
    expect(jsonDecode(store.text!), {
      'server': 'http://h:1',
      'locked': true,
      'address': 'room-1',
      'made': _start.millisecondsSinceEpoch,
    });
  });
}
