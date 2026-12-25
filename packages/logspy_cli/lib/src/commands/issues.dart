import 'package:logspy_mcp/client.dart';

import '../base.dart';
import '../render.dart';

const _ids = Positional('id', 'From `logspy issues list`.', variadic: true);

/// A time in ms as local date and time, or `-`.
String _when(Object? ms) {
  if (ms is! num || ms <= 0) return '-';
  final t = DateTime.fromMillisecondsSinceEpoch(ms.toInt()).toString();
  return t.substring(0, 16);
}

class IssuesListCommand extends LogspyCommand {
  IssuesListCommand(super.cli) {
    argParser
      ..addOption('project', help: 'Only this project.')
      ..addOption(
        'status',
        allowed: [...issueStatuses, 'all'],
        defaultsTo: 'open',
        help: 'Which issues.',
      )
      ..addOption('kind', allowed: issueKinds, help: 'Errors or requests.')
      ..addOption(
        'range',
        allowed: issueRanges,
        defaultsTo: '7d',
        help: 'Count over this time.',
      )
      ..addOption('search', help: 'Text to search for.')
      ..addOption('limit', defaultsTo: '50', help: 'How many, at most 200.');
    addJson();
  }

  @override
  String get name => 'list';

  @override
  String get description =>
      'List issues: stored errors and failed requests (the default).';

  @override
  Future<int> execute() async {
    final limit = number('limit');
    if (limit > 200) usageException('--limit must be at most 200.');
    final range = option('range')!;
    final status = option('status')!;
    final data = await cli.client.issues(
      project: option('project'),
      status: status,
      kind: option('kind'),
      range: range,
      search: option('search'),
      limit: limit,
    );
    if (asJson) {
      cli.json(data);
      return 0;
    }
    final items = [
      if (data['items'] case final List<Object?> list)
        for (final i in list)
          if (i is Map) i,
    ];
    if (items.isEmpty) {
      cli.note(
        'No matching issues in the last $range. Errors are stored only while '
        'reports are on (`logspy settings set reports.errors=true`) and apps '
        'run a LOGSPY newer than 1.2.0.',
      );
      return 0;
    }
    printTable(
      cli,
      ['ID', 'STATUS', 'EVENTS', 'DEVICES', 'LAST SEEN', 'VERSION', 'TITLE'],
      [
        for (final i in items)
          [
            '${i['id']}',
            issueStatusLabel(i),
            '${i['count']}',
            '${i['devices']}',
            _when(i['lastSeen']),
            '${i['lastVersion'] ?? '-'}',
            truncate(oneLine('${i['title']}'), 70),
          ],
      ],
    );
    cli.note('${items.length} of ${data['total']} issue(s), last $range.');
    return 0;
  }
}

class IssuesShowCommand extends LogspyCommand {
  IssuesShowCommand(super.cli) {
    argParser.addOption(
      'range',
      allowed: issueRanges,
      defaultsTo: '7d',
      help: 'Count over this time.',
    );
    addJson();
  }

  @override
  String get name => 'show';

  @override
  String get description => 'Show one issue: stack and what happened before.';

  @override
  List<Positional> get positionals => const [
    Positional('id', 'From `logspy issues list`.'),
  ];

  @override
  List<int> get exitCodes => const [0, 1, 2, 64];

  @override
  Future<int> execute() async {
    final range = option('range')!;
    final detail = await cli.client.issue(values.first, range: range);
    if (asJson) {
      cli.json(detail);
    } else {
      cli.line(describeIssue(detail, range: range));
    }
    return 0;
  }
}

/// `resolve`, `ignore` and `reopen`.
class IssuesStatusCommand extends LogspyCommand {
  IssuesStatusCommand(super.cli, this.name, this.status, this.description) {
    addJson();
  }

  @override
  final String name;

  @override
  final String description;

  /// The status the issues get.
  final String status;

  @override
  List<Positional> get positionals => const [_ids];

  @override
  List<int> get exitCodes => const [0, 1, 2, 64];

  @override
  Future<int> execute() async {
    if (values.length > 200) usageException('At most 200 ids at once.');
    final data = await cli.client.setIssueStatus(values, status);
    if (asJson) {
      cli.json({'status': status, 'ids': values, 'changed': data['changed']});
    } else {
      cli.line(
        'Changed ${data['changed']} of ${values.length} issue(s) to $status.',
      );
    }
    return 0;
  }
}
