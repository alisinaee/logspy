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

  Directory get _folder {
    final given = _directory;
    if (given != null) return given;
    var base = Directory.systemTemp.path;
    final environment = Platform.environment;
    if (Platform.isLinux) {
      final home = environment['HOME'];
      base = environment['XDG_CACHE_HOME'] ?? (home == null ? base : '$home/.cache');
    }
    // Desktop folders are shared between apps, so the executable names one.
    final app =
        Platform.isAndroid || Platform.isIOS ? '' : '-${_hash(Platform.resolvedExecutable)}';
    return Directory('$base${Platform.pathSeparator}logspy$app');
  }

  static String _hash(String text) {
    var hash = 0x811c9dc5;
    for (final unit in text.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16);
  }

  File _file(String slot) {
    final name = project.replaceAll(RegExp('[^A-Za-z0-9_-]'), '_');
    return File('${_folder.path}${Platform.pathSeparator}$name-$slot.jsonl');
  }

  @override
  Future<String?> read(String slot) async {
    final file = _file(slot);
    if (!await file.exists()) return null;
    return file.readAsString();
  }

  @override
  Future<void> write(String slot, String text) async {
    final file = _file(slot);
    await file.parent.create(recursive: true);
    // Written aside and renamed, so a crash leaves the old file whole.
    final next = File('${file.path}.tmp');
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
