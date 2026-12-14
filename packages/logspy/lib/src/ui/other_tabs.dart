import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../model/entries.dart';
import 'export.dart';
import 'widgets.dart';

/// The Routes tab: a timeline of navigation. [entries] are newest first.
class RoutesList extends StatelessWidget {
  /// Creates the list.
  const RoutesList({super.key, required this.entries});

  /// Steps, newest first.
  final List<LogSpyRouteEntry> entries;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return const LsEmpty(
        'No page changes yet. Moves between screens appear here once the app uses the LOGSPY navigator observer.',
      );
    }
    final t = context.lt;
    final runtime = context.runtime;
    final bottom = MediaQuery.paddingOf(context).bottom + 16;
    final line = t.border.withValues(alpha: 0.4);
    return ListView.builder(
      padding: EdgeInsets.only(bottom: bottom, top: 4),
      itemCount: entries.length,
      itemBuilder: (context, i) {
        final e = entries[i];
        final removed = e.operation == 'pop' || e.operation == 'remove' || e.operation == 'close';
        final color = removed ? t.warning : t.success;
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 36,
                child: Column(
                  children: [
                    Expanded(child: Container(width: 2, color: i == 0 ? Colors.transparent : line)),
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                    ),
                    Expanded(
                        child: Container(
                            width: 2, color: i == entries.length - 1 ? Colors.transparent : line)),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 8, 12, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          LsPill(e.operation, color: color),
                          Text(e.kind, style: TextStyle(color: t.mutedForeground, fontSize: 12)),
                          Text(
                            formatClock(runtime, e.time),
                            style: monoStyle(t, size: 11.5, color: t.mutedForeground),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        e.name.isEmpty ? '(unnamed)' : e.name,
                        style: TextStyle(
                            color: t.foreground, fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                      if (e.address.isNotEmpty)
                        Text(e.address, style: monoStyle(t, size: 12, color: t.mutedForeground)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The Storage tab.
class StorageList extends StatelessWidget {
  /// Creates the list.
  const StorageList({
    super.key,
    required this.items,
    required this.loading,
    required this.error,
    required this.enabled,
    required this.onRefresh,
  });

  /// Saved values, or null before the first load.
  final List<MapEntry<String, String>>? items;

  /// Whether a load is running.
  final bool loading;

  /// Why the last load failed.
  final String? error;

  /// Whether the app lets LOGSPY read storage.
  final bool enabled;

  /// Reloads the values.
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final list = items;
    final Widget body;
    if (!enabled) {
      body = const LsEmpty("Storage reading is turned off in this app's LOGSPY setup.");
    } else if (error != null) {
      body = LsEmpty('Could not read storage. $error');
    } else if (list == null) {
      body = const LsEmpty('Reading saved values…');
    } else if (list.isEmpty) {
      body = const LsEmpty(
          'Nothing saved yet. Values the app keeps with SharedPreferences appear here.');
    } else {
      final bottom = MediaQuery.paddingOf(context).bottom + 16;
      body = ListView.builder(
        padding: EdgeInsets.only(bottom: bottom),
        itemCount: list.length,
        itemBuilder: (context, i) => Container(
          decoration: BoxDecoration(border: Border(bottom: hairline(t))),
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                list[i].key,
                style: TextStyle(color: t.accentText, fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              SelectableText(
                list[i].value.isEmpty ? '(empty)' : list[i].value,
                style: monoStyle(t, size: 12.5),
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 14, right: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  list == null
                      ? 'SharedPreferences'
                      : 'SharedPreferences, ${list.length} ${list.length == 1 ? 'value' : 'values'}',
                  style: TextStyle(color: t.mutedForeground, fontSize: 12.5),
                ),
              ),
              IconButton(
                icon: loading
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: t.mutedForeground),
                      )
                    : const Icon(Icons.refresh),
                tooltip: 'Refresh',
                onPressed: loading ? null : onRefresh,
              ),
            ],
          ),
        ),
        Expanded(child: body),
      ],
    );
  }
}

/// The System tab: device facts, then LOGSPY's own messages.
class SystemList extends StatelessWidget {
  /// Creates the list.
  const SystemList({super.key, required this.query});

  /// Lower-case search text, or empty.
  final String query;

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final runtime = context.runtime;
    final system = runtime.system;
    final bottom = MediaQuery.paddingOf(context).bottom + 16;
    bool match(String a, String b) =>
        query.isEmpty || a.toLowerCase().contains(query) || b.toLowerCase().contains(query);
    final messages = runtime.diagnostics.items.reversed
        .where((d) => query.isEmpty || d.message.toLowerCase().contains(query))
        .toList();
    return ListView(
      padding: EdgeInsets.only(top: 6, bottom: bottom),
      children: [
        if (system == null)
          const LsEmpty('Device facts are not ready yet.')
        else
          for (final section in system.sections.entries)
            if (section.value.entries.any((kv) => match(kv.key, kv.value)))
              LsCard(
                title: section.key,
                child: Column(
                  children: [
                    for (final kv in section.value.entries)
                      if (match(kv.key, kv.value)) LsKv(kv.key, kv.value),
                  ],
                ),
              ),
        LsCard(
          title: 'LOGSPY messages',
          trailing: IconButton(
            icon: const Icon(Icons.copy, size: 20),
            tooltip: 'Copy LOGSPY messages',
            onPressed: messages.isEmpty
                ? null
                : () => unawaited(
                    copyText(context, diagnosticsText(runtime), 'LOGSPY messages copied')),
          ),
          child: messages.isEmpty
              ? Text('No messages from LOGSPY.',
                  style: TextStyle(color: t.mutedForeground, fontSize: 13))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final d in messages)
                      Container(
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: d.isWarning ? t.warning.withValues(alpha: 0.14) : null,
                          borderRadius: BorderRadius.circular(8),
                          border: d.isWarning
                              ? Border.all(color: t.warning.withValues(alpha: 0.5))
                              : null,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${formatClock(runtime, d.time)}${d.isWarning ? '  Warning' : ''}',
                              style: monoStyle(
                                t,
                                size: 11.5,
                                color: d.isWarning ? t.warning : t.mutedForeground,
                              ),
                            ),
                            const SizedBox(height: 2),
                            SelectableText(
                              d.message,
                              style: TextStyle(color: t.foreground, fontSize: 13.5, height: 1.35),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
