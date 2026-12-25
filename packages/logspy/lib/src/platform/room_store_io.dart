import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'last_run_store_io.dart' show logSpyFileName, logSpyFolder;
import 'room_store_base.dart';

export 'room_store_base.dart';

/// The native store for [project].
RoomStore createRoomStore(String project) => FileRoomStore(project);

/// One file per project. The first to open it has it for as long as it runs, so
/// a second window, isolate or process of the app gets a room of its own.
class FileRoomStore extends RoomStore {
  /// Creates a store, in [directory] and with [exclusive] set for tests.
  FileRoomStore(this.project, {Directory? directory, bool? exclusive})
      : _directory = directory,
        // An Android app can have a second process. iOS runs only one, and may
        // kill a suspended app that holds a file lock.
        _exclusive = exclusive ?? !Platform.isIOS;

  /// Keeps projects apart.
  final String project;

  final Directory? _directory;
  final bool _exclusive;

  // Open for the life of the process, which holds the lock. Null when another
  // isolate or process has it.
  Future<RandomAccessFile?>? _file;

  // File locks belong to the process on macOS and Linux, so isolates of one
  // process claim the file under this name. The port is set while it is ours.
  String _name = '';
  RawReceivePort? _claim;

  // A file takes one operation at a time.
  Future<void> _last = Future.value();

  Future<RandomAccessFile?> _open() async {
    final folder = _directory ?? logSpyFolder();
    await folder.create(recursive: true);
    final name = '${logSpyFileName(project)}-room.json';
    final path = '${folder.path}${Platform.pathSeparator}$name';
    // In a shared folder, a link could point the file somewhere else.
    if (await FileSystemEntity.isLink(folder.path) || await FileSystemEntity.isLink(path)) {
      return null;
    }
    if (!await _claimFile(path)) return null;
    RandomAccessFile? file;
    try {
      // Append is read and write without emptying the file.
      file = await File(path).open(mode: FileMode.append);
      if (_exclusive) await file.lock(FileLock.exclusive);
      return file;
    } on FileSystemException {
      _release();
      await file?.close();
      // A refused lock: another process has the file.
      if (file != null) return null;
      rethrow;
    }
  }

  // False when another isolate that is alive has [path].
  Future<bool> _claimFile(String path) async {
    _name = 'logspy.room:$path';
    final holder = IsolateNameServer.lookupPortByName(_name);
    if (holder != null) {
      final answer = ReceivePort();
      try {
        holder.send(answer.sendPort);
        await answer.first.timeout(const Duration(milliseconds: 300));
        return false;
      } on TimeoutException {
        // Left behind by a hot restart or by an isolate that ended.
        if (IsolateNameServer.lookupPortByName(_name) == holder) {
          IsolateNameServer.removePortNameMapping(_name);
        }
      } finally {
        answer.close();
      }
    }
    final port = RawReceivePort((Object? asker) {
      if (asker is SendPort) asker.send(true);
    })
      ..keepIsolateAlive = false;
    if (!IsolateNameServer.registerPortWithName(port.sendPort, _name)) {
      port.close();
      return false;
    }
    _claim = port;
    return true;
  }

  void _release() {
    final claim = _claim;
    if (claim == null) return;
    _claim = null;
    IsolateNameServer.removePortNameMapping(_name);
    claim.close();
  }

  /// Closes the file and gives it up, as the end of the app does.
  @visibleForTesting
  Future<void> close() {
    final result = _last.then((_) async {
      final opened = _file;
      _file = null;
      if (opened == null) return;
      await (await opened)?.close();
      _release();
    });
    _last = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  // Reads and writes go through the locked handle: Windows locks are mandatory.
  Future<T> _inTurn<T>(Future<T> Function(RandomAccessFile? file) body) {
    final result = _last.then((_) async => body(await (_file ??= _open())));
    _last = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  @override
  Future<String?> take() => _inTurn((file) async {
        if (file == null) return null;
        final length = await file.length();
        if (length == 0) return null;
        await file.setPosition(0);
        return utf8.decode(await file.read(length));
      });

  @override
  Future<void> keep(String text) => _inTurn((file) async {
        if (file == null) return;
        await file.setPosition(0);
        await file.writeString(text);
        await file.truncate(await file.position());
        await file.flush();
      });
}
