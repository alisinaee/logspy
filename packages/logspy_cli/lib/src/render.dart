import 'package:logspy_mcp/client.dart';

import 'base.dart';

const _levelColors = {'error': '31', 'warn': '33', 'info': '36', 'debug': '2'};

/// Local wall-clock time of an ISO time, or `-`.
String clock(Object? iso) {
  final t = DateTime.tryParse('${iso ?? ''}')?.toLocal();
  if (t == null) return '-';
  String two(int n, [int width = 2]) => '$n'.padLeft(width, '0');
  return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}.'
      '${two(t.millisecond, 3)}';
}

/// Keeps a device from forging further log lines.
String indented(String text) => sanitize(text).replaceAll('\n', '\n    ');

/// Prints one console line.
void printConsole(Cli cli, Map<String, Object?> item, {required bool json}) {
  final view = consoleJson(item);
  if (json) return cli.json(view);
  final level = oneLine('${view['level']}');
  final label = level.toUpperCase().padRight(5);
  final color = _levelColors[level];
  cli.io.out.writeln(
    '${clock(view['time'])} '
    '${color == null ? label : cli.paint(color, label)} '
    '${indented('${view['text']}')}',
  );
}

/// Prints one request on one line.
void printRequest(Cli cli, Map<String, Object?> request, {required bool json}) {
  final view = requestJson(request);
  if (json) return cli.json(view);
  final status = view['pending'] == true ? '...' : '${view['status'] ?? 'ERR'}';
  final label = (status == '0' ? 'ERR' : status).padRight(4);
  final ms = view['durationMs'] == null ? '-' : '${view['durationMs']}ms';
  cli.io.out.writeln(
    '${clock(view['time'])} '
    '${oneLine('${view['method']}').padRight(6)} '
    '${view['failed'] == true ? cli.paint('31', label) : label} '
    '${ms.padLeft(7)}  ${oneLine('${view['url']}')}  '
    '${cli.paint('2', oneLine('${view['id']}'))}',
  );
}

/// Prints columns. Cells are flattened to one line.
void printTable(Cli cli, List<String> header, List<List<String>> rows) {
  final cells = [
    header,
    for (final r in rows) [for (final c in r) oneLine(c)],
  ];
  final widths = [
    for (var i = 0; i < header.length; i++)
      cells.map((r) => r[i].length).reduce((a, b) => a > b ? a : b),
  ];
  for (var i = 0; i < cells.length; i++) {
    final text =
        [
          for (var c = 0; c < header.length; c++)
            cells[i][c].padRight(widths[c]),
        ].join('  ').trimRight();
    cli.io.out.writeln(i == 0 ? cli.paint('1', text) : text);
  }
}
