/// Issues: the errors and failed requests the server stores when reports are
/// on. Their text comes from apps and is untrusted.
library;

import 'format.dart';
import 'text.dart';

/// The states an issue can be in.
const issueStatuses = ['open', 'resolved', 'ignored'];

/// The kinds of issue.
const issueKinds = ['error', 'request'];

/// The time ranges the server counts over.
const issueRanges = ['24h', '7d', '30d'];

/// What is said when the server has no issues at all.
const oldServerForIssues =
    'This LOGSPY server has no issues: it must be newer than 1.2.0. Update the '
    'server, then turn reports on with '
    '`logspy settings set reports.errors=true`.';

final _frame = RegExp(r'^(#\d+\s|at\s)|(package|dart):|\.(dart|js):\d');

/// A frame of the Dart SDK, not a `.dart:12` position.
final _sdk = RegExp(r'(^|[( ])dart:');

/// Splits [stack] into the app's own frames and the others, by the rule the
/// server groups with.
({List<String> app, List<String> framework}) splitStack(String stack) {
  final app = <String>[];
  final framework = <String>[];
  for (final raw in stack.split('\n')) {
    final line = raw.trimRight();
    if (line.trim().isEmpty) continue;
    final own =
        _frame.hasMatch(line.trimLeft()) &&
        !_sdk.hasMatch(line) &&
        !line.contains('package:flutter/') &&
        !line.contains('package:logspy') &&
        !line.contains('main.dart.js');
    (own ? app : framework).add(line);
  }
  return (app: app, framework: framework);
}

Map<Object?, Object?> _map(Object? v) => v is Map ? v : const {};

List<Object?> _list(Object? v) => v is List ? v : const [];

String _text(Object? v) => oneLine('${v ?? '-'}');

/// Keeps app text from forging further lines of the output.
String _block(Object? v) => sanitize('${v ?? ''}').replaceAll('\n', '\n  ');

/// The status of an issue, saying when a resolved one came back.
String issueStatusLabel(Map<Object?, Object?> issue) =>
    '${_text(issue['status'])}'
    '${issue['regressed'] == true ? ' (came back)' : ''}';

/// How long before [error] something happened.
String _before(Object? time, Object? error) {
  final at = toInt(time);
  final end = toInt(error);
  if (at == null || end == null) return '-';
  final ms = end - at;
  return '-${(ms < 0 ? 0 : ms / 1000).toStringAsFixed(1)}s';
}

/// One issue, as `GET /reports/issues/:id` answers it, as plain text: title,
/// status, counts, versions, stack (app frames first) and what happened
/// before. Times are UTC.
String describeIssue(Map<Object?, Object?> detail, {String range = '7d'}) {
  final issue = _map(detail['issue']);
  final latest = _map(detail['latest']);
  String named(Object? list) => [
    for (final e in _list(list))
      '${_text(_map(e)['name'])} (${_text(_map(e)['count'])})',
  ].join(', ');
  final out =
      StringBuffer()
        ..writeln(_text(issue['title']))
        ..writeln('id: ${_text(issue['id'])}')
        ..writeln('kind: ${_text(issue['kind'])}')
        ..writeln('status: ${issueStatusLabel(issue)}')
        ..writeln('project: ${_text(issue['project'])}')
        ..writeln('where: ${_text(issue['culprit'])}')
        ..writeln(
          'last $range: ${_text(issue['count'])} event(s) on '
          '${_text(issue['devices'])} device(s)',
        )
        ..writeln('first seen: ${formatTime(issue['firstSeen'])}')
        ..writeln('last seen: ${formatTime(issue['lastSeen'])}');
  final versions = named(detail['versions']);
  if (versions.isNotEmpty) out.writeln('versions: $versions');
  final systems = named(detail['systems']);
  if (systems.isNotEmpty) out.writeln('systems: $systems');
  if (latest['user'] != null) {
    out.writeln('latest user: ${_text(latest['user'])}');
  }
  final message = '${latest['message'] ?? issue['message'] ?? ''}';
  if (message.isNotEmpty) {
    out.writeln('\nMessage\n  ${_block(truncate(message, maxConsoleLine))}');
  }
  if (latest['request'] is Map) {
    final r = _map(latest['request']);
    final status = toInt(r['status']) ?? 0;
    out
      ..writeln('\nRequest')
      ..writeln(
        '  ${_text(r['method'])} ${_text(r['url'])} -> '
        '${status == 0 ? 'no answer' : '$status'} in '
        '${_text(r['durationMs'])}ms',
      );
  }
  final stack = splitStack('${latest['stack'] ?? ''}');
  if (stack.app.isNotEmpty || stack.framework.isNotEmpty) {
    out.writeln('\nStack (app frames first)');
    for (final f in stack.app.take(30)) {
      out.writeln('  ${oneLine(f.trim())}');
    }
    if (stack.framework.isNotEmpty) {
      out.writeln('  ${stack.framework.length} framework frame(s):');
      for (final f in stack.framework.take(10)) {
        out.writeln('    ${oneLine(f.trim())}');
      }
    }
  }
  final crumbs = _list(latest['crumbs']);
  if (crumbs.isNotEmpty) {
    out.writeln('\nWhat happened before (oldest first)');
    for (final c in crumbs) {
      final crumb = _map(c);
      out.writeln(
        '  ${_before(crumb['time'], latest['time']).padLeft(8)} '
        '${_text(crumb['kind'])} ${_text(crumb['level'])}: '
        '${truncate(_text(crumb['text']), 500)}',
      );
    }
  }
  return out.toString().trimRight();
}
