@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/platform/room_store_io.dart';

// Takes the lock a store takes, says so, and holds it until stdin closes.
const _holder = '''
import 'dart:io';

Future<void> main(List<String> args) async {
  final file = await File(args.single).open(mode: FileMode.append);
  await file.lock(FileLock.exclusive);
  print('locked');
  await stdin.drain<void>();
}
''';

// What a store in another isolate of this process reads. It also tries to write,
// and ends without closing.
Future<String?> _inAnotherIsolate(String folder) => Isolate.run(() async {
      final store = FileRoomStore('my proj', directory: Directory(folder), exclusive: false);
      final text = await store.take();
      await store.keep(text ?? 'other');
      return text;
    });

void main() {
  late Directory folder;

  setUp(() => folder = Directory.systemTemp.createTempSync('logspy_room'));
  // A store holds its file open, and Windows does not delete open files.
  tearDown(() {
    try {
      folder.deleteSync(recursive: true);
    } on FileSystemException {
      // Left for the system to clean.
    }
  });

  File file() => File('${folder.path}${Platform.pathSeparator}my_proj-room.json');

  FileRoomStore store({bool? exclusive}) =>
      FileRoomStore('my proj', directory: folder, exclusive: exclusive);

  test('a new store takes what another kept', () async {
    final first = store(exclusive: false);
    expect(await first.take(), isNull);
    await first.keep('a longer text');
    await first.keep('short ✓');
    await first.close();

    final next = store(exclusive: false);
    expect(await next.take(), 'short ✓');
    await next.keep('');
    await next.close();
    expect(await store(exclusive: false).take(), isNull);
    expect(file().lengthSync(), 0);
  });

  test('a second isolate gets nothing and changes nothing', () async {
    final first = store(exclusive: false);
    await first.keep('kept');
    expect(await _inAnotherIsolate(folder.path), isNull);
    expect(file().readAsStringSync(), 'kept');

    await first.close();
    expect(await _inAnotherIsolate(folder.path), 'kept');
  });

  test('an isolate that ended without closing does not keep the room', () async {
    file().writeAsStringSync('kept');
    expect(await _inAnotherIsolate(folder.path), 'kept');
    expect(await store(exclusive: false).take(), 'kept');
  });

  test('calls made at once are done in turn', () async {
    final one = store();
    final kept = one.keep('first');
    final first = one.take();
    final replaced = one.keep('second');
    final second = one.take();
    await Future.wait([kept, replaced]);
    expect(await first, 'first');
    expect(await second, 'second');
  });

  test('a link in the place of the file is not followed', () async {
    final other = File('${folder.path}${Platform.pathSeparator}other.txt')
      ..writeAsStringSync('not ours');
    Link(file().path).createSync(other.path);
    final one = store();
    expect(await one.take(), isNull);
    await one.keep('room');
    expect(other.readAsStringSync(), 'not ours');
  }, skip: Platform.isWindows ? 'Links need extra rights on Windows' : null);

  test('a second process gets nothing and changes nothing', () async {
    file().writeAsStringSync('kept');
    final script = File('${folder.path}${Platform.pathSeparator}holder.dart')
      ..writeAsStringSync(_holder);
    final dart = [
      Platform.environment['FLUTTER_ROOT']!,
      'bin',
      'cache',
      'dart-sdk',
      'bin',
      Platform.isWindows ? 'dart.exe' : 'dart',
    ].join(Platform.pathSeparator);
    final process = await Process.start(dart, [script.path, file().path]);
    addTearDown(process.kill);
    final lines = process.stdout.transform(utf8.decoder).transform(const LineSplitter());
    await lines.firstWhere((line) => line == 'locked');

    final second = store(exclusive: true);
    expect(await second.take(), isNull);
    await second.keep('other');

    await process.stdin.close();
    await process.exitCode;
    expect(file().readAsStringSync(), 'kept');
    expect(await store(exclusive: true).take(), 'kept');
  });
}
