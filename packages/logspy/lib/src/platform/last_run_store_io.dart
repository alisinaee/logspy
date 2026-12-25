import 'dart:io';

import 'last_run_store_base.dart';

export 'last_run_store_base.dart';

/// The native store for [project].
LastRunStore createLastRunStore(String project) => FileLastRunStore(project);

/// One file per slot. Android, iOS and macOS use the app's temporary folder;
/// Linux uses the user's cache folder, since `/tmp` is shared.
class FileLastRunStore extends LastRunStore {
  /// Creates a store, in [directory] for tests.
  FileLastRunStore(this.project, {Directory? directory}) : _directory = directory;

  /// Keeps projects apart.
  final String project;

  final Directory? _directory;

  @override
  int get maxBytes => 1024 * 1024;

  File _file(String slot) {
    final folder = _directory ?? logSpyFolder();
    return File('${folder.path}${Platform.pathSeparator}${logSpyFileName(project)}-$slot.jsonl');
  }

  @override
  Future<String?> read(String slot) async {
    final file = _file(slot);
    if (await FileSystemEntity.isLink(file.path)) return null;
    if (!await file.exists()) return null;
    return file.readAsString();
  }

  @override
  Future<void> write(String slot, String text) async {
    final file = _file(slot);
    await file.parent.create(recursive: true);
    if (await FileSystemEntity.isLink(file.parent.path) ||
        await FileSystemEntity.isLink(file.path)) {
      return;
    }
    // Written aside and renamed, so a crash leaves the old file whole.
    final next = File('${file.path}.tmp');
    if (await FileSystemEntity.isLink(next.path)) {
      await Link(next.path).delete();
    }
    await next.writeAsString(text, flush: true);
    await next.rename(file.path);
  }

  @override
  Future<void> delete(String slot) async {
    final file = _file(slot);
    for (final f in [file, File('${file.path}.tmp')]) {
      if (await f.exists()) await f.delete();
    }
  }
}

/// Where LOGSPY keeps its files on this platform.
Directory logSpyFolder() {
  var base = Directory.systemTemp.path;
  final environment = Platform.environment;
  var scope = '';
  if (Platform.isLinux) {
    final home = environment['HOME'];
    final xdgCache = environment['XDG_CACHE_HOME'];
    final xdgRuntime = environment['XDG_RUNTIME_DIR'];
    if (xdgCache != null && xdgCache.isNotEmpty) {
      base = xdgCache;
    } else if (home != null && home.isNotEmpty) {
      base = '$home/.cache';
    } else if (xdgRuntime != null && xdgRuntime.isNotEmpty) {
      base = xdgRuntime;
    } else {
      // Shared /tmp fallback: isolate per user/process.
      final user = (environment['USER'] ?? environment['LOGNAME'] ?? '$pid')
          .replaceAll(RegExp('[^A-Za-z0-9_-]'), '_');
      scope = '-$user';
    }
  }
  // Desktop folders are shared between apps, so the executable names one.
  final app = Platform.isAndroid || Platform.isIOS ? '' : '-${_hash(Platform.resolvedExecutable)}';
  return Directory('$base${Platform.pathSeparator}logspy$scope$app');
}

/// [project] as part of a file name.
String logSpyFileName(String project) => project.replaceAll(RegExp('[^A-Za-z0-9_-]'), '_');

String _hash(String text) {
  var hash = 0x811c9dc5;
  for (final unit in text.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  return hash.toRadixString(16);
}
