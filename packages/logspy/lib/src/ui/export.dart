import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

import '../core/runtime.dart';
import '../core/version.dart';
import '../format/curl.dart';
import '../model/entries.dart';
import '../platform/platform.dart' as platform;
import 'widgets.dart';

String _two(int n) => n.toString().padLeft(2, '0');

/// `HH:mm:ss.SSS`, plus the zone label when the zone is not the device's.
String formatClock(LogSpyRuntime runtime, DateTime time) {
  final zone = runtime.config.timeZone;
  final d = zone.convert(time);
  final text =
      '${_two(d.hour)}:${_two(d.minute)}:${_two(d.second)}.${d.millisecond.toString().padLeft(3, '0')}';
  return zone.isLocal ? text : '$text ${zone.label}';
}

/// `HH:mm` in the configured zone.
String formatHourMinute(LogSpyRuntime runtime, DateTime time) {
  final d = runtime.config.timeZone.convert(time);
  return '${_two(d.hour)}:${_two(d.minute)}';
}

/// `yyyy-MM-dd HH:mm:ss` in the configured zone.
String formatDateTime(LogSpyRuntime runtime, DateTime time) {
  final d = runtime.config.timeZone.convert(time);
  return '${d.year}-${_two(d.month)}-${_two(d.day)} ${_two(d.hour)}:${_two(d.minute)}:${_two(d.second)}';
}

/// `logspy-<yyyyMMdd-HHmmss>.txt`.
String exportFileName(LogSpyRuntime runtime, [DateTime? now]) {
  final d = runtime.config.timeZone.convert(now ?? DateTime.now());
  return 'logspy-${d.year}${_two(d.month)}${_two(d.day)}-${_two(d.hour)}${_two(d.minute)}${_two(d.second)}.txt';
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
  final system = runtime.system;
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
  final out = StringBuffer()
    ..writeln('LOGSPY export')
    ..writeln(
        'Time: ${formatDateTime(runtime, DateTime.now())} ${runtime.config.timeZone.isLocal ? '' : runtime.config.timeZone.label}'
            .trimRight())
    ..writeln('Project: ${runtime.config.project}')
    ..writeln('Server: ${runtime.endpoints.server}')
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

/// Saves or shares [content] as a text file. Never throws.
Future<void> exportToDevice(LogSpyUi ui, String content) async {
  final runtime = ui.runtime;
  final fileName = exportFileName(runtime);
  try {
    if (kIsWeb) {
      final ok = platform.browserDownload(fileName, content, 'text/plain');
      ui.toast(ok ? 'Downloading $fileName' : 'Could not start the download.');
    } else if (defaultTargetPlatform == TargetPlatform.linux) {
      final path = platform.saveToDownloads(fileName, content);
      ui.toast(path == null ? 'Could not save the file.' : 'Saved to $path');
    } else {
      final bytes = Uint8List.fromList(utf8.encode(content));
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, mimeType: 'text/plain', name: fileName)],
          fileNameOverrides: [fileName],
          // iPad shows the share sheet as a popover and needs an anchor.
          sharePositionOrigin: _screenCenter(),
        ),
      );
    }
  } catch (error) {
    ui.toast('Could not export: ${plainError(error)}');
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
