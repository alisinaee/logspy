import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../model/entries.dart';
import 'export.dart';
import 'live_list.dart';
import 'widgets.dart';

/// The Routes tab: a timeline of navigation. [entries] are newest first.
class RoutesList extends StatelessWidget {
  /// Creates the list.
  const RoutesList({super.key, required this.entries, required this.place, this.emptyText});

  /// Steps, newest first.
  final List<LogSpyRouteEntry> entries;

  /// Where the list is.
  final LsListPlace place;

  /// Shown when [entries] is empty.
  final String? emptyText;

  @override
  Widget build(BuildContext context) {
    final s = context.ls;
    if (entries.isEmpty) return LsEmpty(emptyText ?? s.routesEmpty);
    final t = context.lt;
    final runtime = context.runtime;
    final line = t.border.withValues(alpha: 0.4);
    return LsNewestFirst(
      key: ObjectKey(place),
      entries: entries,
      place: place,
      keyOf: ObjectKey.new,
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 16, top: 4),
      itemBuilder: (context, shown, i) {
        final e = shown[i];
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
                            width: 2, color: i == shown.length - 1 ? Colors.transparent : line)),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(0, 8, 12, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          LsPill(s.terms[e.operation] ?? e.operation, color: color),
                          Text(s.terms[e.kind] ?? e.kind,
                              style: TextStyle(color: t.mutedForeground, fontSize: 12)),
                          Text(
                            formatClock(runtime, e.time),
                            textDirection: TextDirection.ltr,
                            style: monoStyle(t, size: 11.5, color: t.mutedForeground),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        e.isNamed ? e.name : s.unnamed,
                        textDirection: e.isNamed ? TextDirection.ltr : null,
                        style: TextStyle(
                            color: t.foreground, fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                      if (e.address.isNotEmpty && e.address != e.name)
                        Text(e.address,
                            textDirection: TextDirection.ltr,
                            style: monoStyle(t, size: 12, color: t.mutedForeground)),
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
    this.emptyText,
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

  /// Shown when [items] is empty.
  final String? emptyText;

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final s = context.ls;
    final list = items;
    final Widget body;
    if (!enabled) {
      body = LsEmpty(s.storageOff);
    } else if (error != null) {
      body = LsEmpty(context.ui.fill(s.storageFailed, {'error': error!}));
    } else if (list == null) {
      body = LsEmpty(s.storageReading);
    } else if (list.isEmpty) {
      body = LsEmpty(emptyText ?? s.storageEmpty);
    } else {
      final bottom = MediaQuery.paddingOf(context).bottom + 16;
      body = ListView.builder(
        padding: EdgeInsets.only(bottom: bottom),
        itemCount: list.length,
        itemBuilder: (context, i) => Container(
          decoration: BoxDecoration(border: Border(bottom: hairline(t))),
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          width: double.infinity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                list[i].key,
                textDirection: TextDirection.ltr,
                style: TextStyle(color: t.accentText, fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              SelectableText(
                list[i].value.isEmpty ? s.emptyValue : list[i].value,
                textDirection: list[i].value.isEmpty ? null : TextDirection.ltr,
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
          padding: const EdgeInsetsDirectional.only(start: 14, end: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  list == null
                      ? s.storageHeader
                      : context.ui.fill(
                          list.length == 1 ? s.storageHeaderOne : s.storageHeaderMany,
                          {'count': list.length},
                        ),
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
                tooltip: s.refresh,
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
    final system = runtime.system?.refreshed();
    final s = context.ls;
    String term(String word) => s.terms[word] ?? word;
    final bottom = MediaQuery.paddingOf(context).bottom + 16;
    bool match(String a, String b) =>
        query.isEmpty ||
        a.toLowerCase().contains(query) ||
        term(a).toLowerCase().contains(query) ||
        b.toLowerCase().contains(query);
    final messages = runtime.diagnostics.items.reversed
        .where((d) => query.isEmpty || d.message.toLowerCase().contains(query))
        .toList();
    final matchedSections = system == null
        ? const <MapEntry<String, Map<String, String>>>[]
        : [
            for (final section in system.sections.entries)
              if (section.value.entries.any((kv) => match(kv.key, kv.value))) section,
          ];
    if (query.isNotEmpty &&
        matchedSections.isEmpty &&
        messages.isEmpty &&
        (system != null || runtime.diagnostics.items.isNotEmpty)) {
      return LsEmpty(s.systemNoMatch);
    }
    return ListView(
      padding: EdgeInsets.only(top: 6, bottom: bottom),
      children: [
        if (system == null)
          LsEmpty(s.factsNotReady)
        else
          for (final section in matchedSections)
            LsCard(
              title: term(section.key),
              child: Column(
                children: [
                  for (final kv in section.value.entries)
                    if (match(kv.key, kv.value)) LsKv(term(kv.key), kv.value),
                ],
              ),
            ),
        if (query.isEmpty || messages.isNotEmpty)
          LsCard(
            title: s.logspyMessages,
            trailing: IconButton(
              icon: const Icon(Icons.copy, size: 20),
              tooltip: s.copyMessages,
              onPressed: messages.isEmpty
                  ? null
                  : () => unawaited(copyText(context, diagnosticsText(runtime), s.messagesCopied)),
            ),
            child: messages.isEmpty
                ? Text(s.noMessages, style: TextStyle(color: t.mutedForeground, fontSize: 13))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final d in messages)
                        Container(
                          margin: const EdgeInsets.symmetric(vertical: 3),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: d.isWarning ? t.warning.withValues(alpha: 0.14) : null,
                            borderRadius: BorderRadius.circular(corner(t, 8)),
                            border: d.isWarning
                                ? Border.all(color: t.warning.withValues(alpha: 0.5))
                                : null,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${formatClock(runtime, d.time)}${d.isWarning ? '  ${s.warning}' : ''}',
                                style: monoStyle(
                                  t,
                                  size: 11.5,
                                  color: d.isWarning ? t.warning : t.mutedForeground,
                                ),
                              ),
                              const SizedBox(height: 2),
                              SelectableText(
                                d.message,
                                textDirection: TextDirection.ltr,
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
