import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/widgets.dart';

import '../core/runtime.dart';
import '../core/version.dart';
import '../format/curl.dart';
import '../model/entries.dart';
import '../platform/platform.dart' as platform;
import '../platform/share_file.dart' as platform;
import 'widgets.dart';

String _two(int n) => n.toString().padLeft(2, '0');

/// `HH:mm:ss.SSS`, plus the zone label when the zone is not the device's.
String formatClock(LogSpyRuntime runtime, DateTime time) {
  final zone = runtime.timeZone;
  final d = zone.convert(time);
  final text =
      '${_two(d.hour)}:${_two(d.minute)}:${_two(d.second)}.${d.millisecond.toString().padLeft(3, '0')}';
  return zone.isLocal ? text : '$text ${zone.label}';
}

/// `HH:mm` in the configured zone.
String formatHourMinute(LogSpyRuntime runtime, DateTime time) {
  final d = runtime.timeZone.convert(time);
  return '${_two(d.hour)}:${_two(d.minute)}';
}

/// `yyyy-MM-dd HH:mm:ss` in the configured zone.
String formatDateTime(LogSpyRuntime runtime, DateTime time) {
  final d = runtime.timeZone.convert(time);
  return '${d.year}-${_two(d.month)}-${_two(d.day)} ${_two(d.hour)}:${_two(d.minute)}:${_two(d.second)}';
}

/// `logspy-<yyyyMMdd-HHmmss>.txt`, or `logspy-<part>-<yyyyMMdd-HHmmss>.<ext>`.
String exportFileName(
  LogSpyRuntime runtime, [
  DateTime? now,
  String extension = 'txt',
  String? part,
]) {
  final d = runtime.timeZone.convert(now ?? DateTime.now());
  final stamp =
      '${d.year}${_two(d.month)}${_two(d.day)}-${_two(d.hour)}${_two(d.minute)}${_two(d.second)}';
  final section = part == null || part.isEmpty ? '' : '$part-';
  return 'logspy-$section$stamp.$extension';
}

/// Console lines as text, in the order given.
String consoleText(LogSpyRuntime runtime, Iterable<LogSpyLogEntry> entries) {
  final out = StringBuffer();
  for (final e in entries) {
    final tag = e.tag == null ? '' : ' [${e.tag}]';
    out.writeln('[${formatClock(runtime, e.time)}] ${e.level.name.toUpperCase()}$tag ${e.text}');
    final stack = e.stackTrace;
    if (stack != null && stack.isNotEmpty) out.writeln(stack);
  }
  return out.toString().trimRight();
}

/// Requests as text, in the order given.
String networkText(LogSpyRuntime runtime, Iterable<LogSpyNetworkEntry> entries) {
  final parts = <String>[];
  for (final e in entries) {
    parts.add('[${formatClock(runtime, e.startTime)}]\n${describeRequest(e)}');
  }
  return parts.join('\n\n----------\n\n');
}

/// Route steps as text.
String routesText(LogSpyRuntime runtime, Iterable<LogSpyRouteEntry> entries) {
  final out = StringBuffer();
  for (final e in entries) {
    final address = e.address.isEmpty ? '' : ' ${e.address}';
    out.writeln('[${formatClock(runtime, e.time)}] ${e.operation} ${e.kind} ${e.name}$address');
  }
  return out.toString().trimRight();
}

/// Saved values as text.
String storageText(Iterable<MapEntry<String, String>> items) =>
    items.map((e) => '${e.key}: ${e.value}').join('\n');

/// Device facts as text.
String systemText(LogSpyRuntime runtime) {
  final system = runtime.system?.refreshed();
  final out = StringBuffer();
  if (system != null) {
    system.sections.forEach((title, values) {
      out.writeln('$title:');
      values.forEach((k, v) => out.writeln('  $k: $v'));
    });
  }
  return out.toString().trimRight();
}

/// LOGSPY's own messages as text.
String diagnosticsText(LogSpyRuntime runtime) {
  final out = StringBuffer();
  for (final d in runtime.diagnostics.items) {
    out.writeln('[${formatClock(runtime, d.time)}] ${d.isWarning ? 'WARN ' : ''}${d.message}');
  }
  return out.toString().trimRight();
}

/// Everything the viewer has, as one text file.
String fullExport(LogSpyRuntime runtime, {List<MapEntry<String, String>> storage = const []}) {
  final store = runtime.store;
  final zone = runtime.timeZone;
  final zoneLabel = zone.isLocal ? '' : ' ${zone.label}';
  final out = StringBuffer()
    ..writeln('LOGSPY export')
    ..writeln('Time: ${formatDateTime(runtime, DateTime.now())}$zoneLabel')
    ..writeln('Project: ${runtime.config.project}')
    ..writeln('Server: ${runtime.endpoints.hasServer ? runtime.endpoints.server : 'none'}')
    ..writeln('LOGSPY: $logspyVersion');
  void section(String title, String body) {
    out
      ..writeln()
      ..writeln('===== $title =====')
      ..writeln(body.isEmpty ? '(nothing)' : body);
  }

  section('Console', consoleText(runtime, store.logs));
  section('Network', networkText(runtime, store.requests.where(store.showsRequest)));
  section('Routes', routesText(runtime, store.routes));
  section('Errors', consoleText(runtime, store.errors));
  section('Storage', storageText(storage));
  section('System', systemText(runtime));
  section('LOGSPY messages', diagnosticsText(runtime));
  return out.toString();
}

List<T> _tail<T>(Iterable<T> items, int max) {
  final list = items is List<T> ? items : items.toList();
  return list.length <= max ? list : list.sublist(list.length - max);
}

/// Concise Markdown bug report ready to paste into GitHub, Jira, or Slack.
String markdownBugReport(
  LogSpyRuntime runtime, {
  List<MapEntry<String, String>> storage = const [],
}) {
  final store = runtime.store;
  final zone = runtime.timeZone;
  final zoneLabel = zone.isLocal ? '' : ' ${zone.label}';
  final out = StringBuffer()
    ..writeln('# Bug Report')
    ..writeln()
    ..writeln('- **Time:** ${formatDateTime(runtime, DateTime.now())}$zoneLabel')
    ..writeln('- **Project:** ${runtime.config.project}')
    ..writeln('- **LOGSPY:** $logspyVersion');

  final system = runtime.system?.refreshed();
  if (system != null) {
    final app = system.sections['App'];
    if (app != null && app.isNotEmpty) {
      final summary = app.entries.map((e) => '${e.key}: ${e.value}').join(', ');
      out.writeln('- **App:** $summary');
    }
    final device = system.sections['Device'];
    if (device != null && device.isNotEmpty) {
      final summary = device.entries
          .where((e) => e.key == 'Model' || e.key == 'OS' || e.key == 'Brand')
          .map((e) => e.value)
          .join(' ');
      if (summary.isNotEmpty) out.writeln('- **Device:** $summary');
    }
    if (system.os.isNotEmpty) {
      out.writeln('- **OS:** ${system.os} ${system.osVersion}'.trimRight());
    }
  }

  final errors = _tail(store.errors, 10);
  out
    ..writeln()
    ..writeln('## Recent Errors (${errors.length})');
  if (errors.isEmpty) {
    out.writeln('_None_');
  } else {
    for (final e in errors) {
      final tag = e.tag == null ? '' : ' [${e.tag}]';
      out.writeln('- `[${formatClock(runtime, e.time)}]`$tag ${e.text}');
      final stack = e.stackTrace;
      if (stack != null && stack.isNotEmpty) {
        out
          ..writeln('```')
          ..writeln(stack.trimRight())
          ..writeln('```');
      }
    }
  }

  final failed = _tail(
    store.requests.where((r) => store.showsRequest(r) && r.isFailed),
    15,
  );
  out
    ..writeln()
    ..writeln('## Failed Requests (${failed.length})');
  if (failed.isEmpty) {
    out.writeln('_None_');
  } else {
    for (final r in failed) {
      final status = r.status > 0 ? '${r.status}' : (r.error ?? 'failed');
      final ms = r.duration == null ? '-' : '${r.duration!.inMilliseconds}ms';
      out.writeln('- `${r.method}` `${r.url}` — **$status** ($ms)');
    }
  }

  final routes = _tail(store.routes, 20);
  out
    ..writeln()
    ..writeln('## Navigation Trail (${routes.length})');
  if (routes.isEmpty) {
    out.writeln('_None_');
  } else {
    for (final r in routes) {
      final address = r.address.isEmpty ? '' : ' `${r.address}`';
      out.writeln(
          '- `[${formatClock(runtime, r.time)}]` ${r.operation} ${r.kind} ${r.name}$address');
    }
  }

  final logs = _tail(store.logs, 30);
  out
    ..writeln()
    ..writeln('## Recent Console (${logs.length})');
  if (logs.isEmpty) {
    out.writeln('_None_');
  } else {
    out.writeln('```');
    for (final l in logs) {
      final tag = l.tag == null ? '' : ' [${l.tag}]';
      out.writeln('[${formatClock(runtime, l.time)}] ${l.level.name.toUpperCase()}$tag ${l.text}');
    }
    out.writeln('```');
  }

  if (storage.isNotEmpty) {
    out
      ..writeln()
      ..writeln('## Storage (${storage.length})');
    for (final entry in _tail(storage, 25)) {
      out.writeln('- `${entry.key}`: `${entry.value}`');
    }
  }

  return out.toString().trimRight();
}

/// Saves or shares [content] as a text file, or as a HAR file with [har].
/// Never throws.
Future<void> exportToDevice(
  LogSpyController ui,
  String content, {
  bool har = false,
  String? part,
}) async {
  final runtime = ui.runtime;
  final fileName = exportFileName(runtime, null, har ? 'har' : 'txt', part);
  final mimeType = har ? 'application/json' : 'text/plain';
  final s = runtime.look.strings;
  try {
    if (kIsWeb) {
      final ok = platform.browserDownload(fileName, content, mimeType);
      ui.toast(ok ? ui.fill(s.downloading, {'name': fileName}) : s.downloadFailed);
    } else if (defaultTargetPlatform == TargetPlatform.linux) {
      final path = platform.saveToDownloads(fileName, content);
      ui.toast(path == null ? s.saveFailed : ui.fill(s.savedTo, {'path': path}));
    } else {
      // iPad shows the share sheet as a popover and needs an anchor.
      await platform.shareTextFile(fileName, content, origin: _screenCenter(), mimeType: mimeType);
    }
  } catch (error) {
    ui.toast(ui.fill(s.exportFailed, {'error': plainError(error)}));
  }
}

Rect? _screenCenter() {
  try {
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final size = view.physicalSize / view.devicePixelRatio;
    return Rect.fromCenter(center: size.center(Offset.zero), width: 1, height: 1);
  } catch (_) {
    return null;
  }
}
