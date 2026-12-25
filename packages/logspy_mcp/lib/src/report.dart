import 'api.dart';
import 'device.dart';
import 'format.dart';
import 'session.dart';
import 'text.dart';
import 'views.dart';

/// Fences [text] so backticks inside it cannot close the block.
String _fence(String text, [String language = '']) {
  var longest = 2;
  for (final m in RegExp('`+').allMatches(text)) {
    if (m[0]!.length > longest) longest = m[0]!.length;
  }
  final ticks = '`' * (longest + 1);
  return '$ticks$language\n$text\n$ticks';
}

/// A Markdown bug report: device, user, last errors with stacks, failed
/// requests with cURL and the last routes. Secrets in URLs are hidden.
String buildBugReport(
  LogspyDevice device,
  DeviceSession session, {
  int errors = 5,
  int requests = 5,
  int routes = 10,
}) {
  List<T> last<T>(List<T> list, int n) =>
      list.length <= n ? list : list.sublist(list.length - n);
  final out = StringBuffer();
  void row(String name, Object? value) {
    if (value != null && '$value'.isNotEmpty) {
      out.writeln('- $name: ${oneLine('$value')}');
    }
  }

  out
    ..writeln(
      '# Bug report: ${oneLine(device.title.isEmpty ? device.name : device.title)}',
    )
    ..writeln()
    ..writeln('## Device');
  row('Device', device.name);
  row('OS', device.os);
  row('SDK', device.sdk);
  row('Project', device.project);
  row('Address', device.address);
  row('Connected', session.isOnline ? 'yes' : 'no');
  row('Tracking', device.trackingLabel);
  row('Recording since', device.recordingSince?.toIso8601String());

  out
    ..writeln()
    ..writeln('## User');
  if (device.user == null && device.traits.isEmpty) {
    out.writeln('Not identified.');
  } else {
    row('Id', device.user);
    for (final e in device.traits.entries) {
      row(oneLine(e.key), e.value);
    }
  }

  final failures = [
    for (final c in session.stepsAndErrors)
      if (c['logType'] == 'error') c,
  ];
  out
    ..writeln()
    ..writeln('## Errors (${failures.length})');
  if (failures.isEmpty) out.writeln('None.');
  for (final e in last(failures, errors)) {
    out
      ..writeln()
      ..writeln(
        '${formatTime(e['time'])}'
        '${e['url'] == null ? '' : ' on `${oneLine('${e['url']}')}`'}',
      )
      ..writeln(_fence(truncate(sanitize(consoleDisplay(e)), 8000)));
  }

  final failed = session.requests.where(isFailed).toList();
  out
    ..writeln()
    ..writeln('## Failed requests (${failed.length})');
  if (failed.isEmpty) out.writeln('None.');
  for (final r in last(failed, requests)) {
    out
      ..writeln()
      ..writeln(
        '### ${oneLine(methodLabel(r))} ${statusLabel(r)} '
        '`${oneLine('${r['url'] ?? ''}')}`',
      )
      ..writeln('${formatTime(r['startTime'])}, ${durationLabel(r)}');
    final body = bodyText(r['response']);
    if (body.isNotEmpty) {
      out.writeln(_fence(truncate(sanitize(body), 2000)));
    }
    out.writeln(_fence(sanitize(curlFor(r)), 'sh'));
  }

  final steps = routeSteps(session.stepsAndErrors);
  out
    ..writeln()
    ..writeln('## Last routes');
  if (steps.isEmpty) out.writeln('None.');
  for (final s in last(steps, routes)) {
    out.writeln(
      oneLine(
        '- ${s['time'] ?? '-'} ${s['operation']} ${s['kind']} '
        '"${s['name']}" ${s['address']}',
      ),
    );
  }
  return redact(out.toString().trimRight());
}
