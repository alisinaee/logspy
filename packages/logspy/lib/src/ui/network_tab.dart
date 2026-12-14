// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../model/entries.dart';
import 'export.dart';
import 'theme.dart';
import 'widgets.dart';

/// Which requests the Network tab lists.
enum NetFilter {
  /// Every request.
  all,

  /// Failed requests.
  failed,

  /// Requests still running.
  pending,
}

/// The colour for a request's status.
Color statusColor(LogSpyTheme t, LogSpyNetworkEntry e) {
  if (!e.isDone) return t.mutedForeground;
  if (e.error != null || e.status == 0) return t.destructive;
  if (e.status >= 400) return t.destructive;
  if (e.status >= 300) return t.info;
  if (e.status >= 200) return t.success;
  return t.mutedForeground;
}

/// The short status text.
String statusLabel(LogSpyNetworkEntry e) {
  if (!e.isDone) return 'Pending';
  if (e.error != null || e.status == 0) return 'Failed';
  return '${e.status}';
}

/// `123 ms` or `1.2 s`.
String durationLabel(Duration? d) {
  if (d == null) return '';
  final ms = d.inMilliseconds;
  return ms < 1000 ? '$ms ms' : '${(ms / 1000).toStringAsFixed(ms < 10000 ? 2 : 1)} s';
}

/// The path and query of a request URL.
String requestPath(LogSpyNetworkEntry e) {
  final path = e.url.path.isEmpty ? '/' : e.url.path;
  return e.url.hasQuery ? '$path?${e.url.query}' : path;
}

/// The host and port of a request URL.
String requestHost(LogSpyNetworkEntry e) =>
    e.url.hasPort && e.url.port != 0 ? '${e.url.host}:${e.url.port}' : e.url.host;

/// The Network list. [entries] are newest first.
class NetworkList extends StatelessWidget {
  /// Creates the list.
  const NetworkList(
      {super.key, required this.entries, required this.emptyText, required this.onOpen});

  /// Requests, newest first.
  final List<LogSpyNetworkEntry> entries;

  /// Shown when [entries] is empty.
  final String emptyText;

  /// Opens a request's detail page.
  final void Function(LogSpyNetworkEntry entry) onOpen;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return LsEmpty(emptyText);
    final t = context.lt;
    final runtime = context.runtime;
    final bottom = MediaQuery.paddingOf(context).bottom + 16;
    return ListView.builder(
      padding: EdgeInsets.only(bottom: bottom),
      itemCount: entries.length,
      itemBuilder: (context, i) {
        final e = entries[i];
        final color = statusColor(t, e);
        return InkWell(
          key: ValueKey(e.id),
          onTap: () => onOpen(e),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            decoration: BoxDecoration(
                border: Border(bottom: hairline(t), left: BorderSide(color: color, width: 4))),
            padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(e.method,
                        style: TextStyle(
                            color: t.foreground, fontSize: 12.5, fontWeight: FontWeight.w800)),
                    const SizedBox(width: 8),
                    LsPill(statusLabel(e), color: color, mono: true),
                    const Spacer(),
                    if (e.duration != null)
                      Text(durationLabel(e.duration),
                          style: TextStyle(color: t.mutedForeground, fontSize: 12)),
                    const SizedBox(width: 8),
                    Text(
                      formatClock(runtime, e.startTime),
                      style: monoStyle(t, size: 11, color: t.mutedForeground),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  requestPath(e),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: monoStyle(t, size: 13),
                ),
                Text(
                  requestHost(e),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: t.mutedForeground, fontSize: 12),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
