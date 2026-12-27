import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../model/entries.dart';
import '../model/websocket_entry.dart';
import 'export.dart';
import 'live_list.dart';
import 'strings.dart';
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
  if (e.isPending) return t.mutedForeground;
  if (e is LogSpyWebSocketEntry) {
    if (e.isFailed) return t.destructive;
    return e.closeCode == null ? t.success : t.mutedForeground;
  }
  if (e.error != null || e.status == 0) return t.destructive;
  if (e.status >= 400) return t.destructive;
  if (e.status >= 300) return t.info;
  if (e.status >= 200) return t.success;
  return t.mutedForeground;
}

/// What [kind] is called in the settings and on the page of a request.
String kindLabel(LogSpyStrings s, LogSpyNetworkKind kind) => switch (kind) {
      LogSpyNetworkKind.api => s.kindApi,
      LogSpyNetworkKind.image => s.kindImage,
      LogSpyNetworkKind.media => s.kindMedia,
      LogSpyNetworkKind.other => s.kindOther,
    };

/// The method, or what stands in its place.
String methodText(LogSpyNetworkEntry e) => e is LogSpyWebSocketEntry ? 'WS' : e.method;

/// The short status text.
String statusText(LogSpyStrings s, LogSpyNetworkEntry e) {
  if (e.isPending) return s.filterPending;
  if (e.error != null) return s.filterFailed;
  if (e is LogSpyWebSocketEntry) {
    final code = e.closeCode;
    return code == null ? s.socketOpen : s.socketClosed.replaceAll('{code}', '$code');
  }
  return e.status == 0 ? s.filterFailed : '${e.status}';
}

/// `123 ms` or `1.2 s`.
String durationLabel(Duration? d, [LogSpyStrings s = const LogSpyStrings()]) {
  if (d == null) return '';
  final ms = d.inMilliseconds;
  return ms < 1000
      ? s.durationMs.replaceAll('{count}', '$ms')
      : s.durationSeconds.replaceAll('{count}', (ms / 1000).toStringAsFixed(ms < 10000 ? 2 : 1));
}

/// The path and query of a request URL.
String requestPath(LogSpyNetworkEntry e) {
  final path = e.url.path.isEmpty ? '/' : e.url.path;
  return e.url.hasQuery ? '$path?${e.url.query}' : path;
}

const int _maxOperationBody = 64 * 1024;
final Expando<({String? body, String? name})> _operationCache =
    Expando<({String? body, String? name})>();

String? _parseOperationName(String body) {
  var i = 0;
  while (i < body.length) {
    final c = body.codeUnitAt(i);
    if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D) {
      i++;
    } else {
      break;
    }
  }
  if (i >= body.length || body.codeUnitAt(i) != 0x7B) return null;
  if (!body.contains('"operationName"')) return null;
  try {
    final Object? decoded = jsonDecode(body);
    if (decoded is! Map<Object?, Object?>) return null;
    final raw = decoded['operationName'];
    if (raw is! String) return null;
    final clean = raw.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();
    return clean.isEmpty ? null : clean;
  } catch (_) {
    return null;
  }
}

/// The GraphQL `operationName` from a JSON request body, or `null`.
String? graphqlOperationName(LogSpyNetworkEntry e) {
  final body = e.requestBody;
  if (body == null || body.isEmpty || body.length > _maxOperationBody) return null;
  final cached = _operationCache[e];
  if (cached != null && identical(cached.body, body)) return cached.name;
  final name = _parseOperationName(body);
  _operationCache[e] = (body: body, name: name);
  return name;
}

/// The path of a request, plus its GraphQL operation name when it has one.
String requestLabel(LogSpyNetworkEntry e) {
  final path = requestPath(e);
  final op = graphqlOperationName(e);
  return op == null ? path : '$path · $op';
}

/// The host and port of a request URL.
String requestHost(LogSpyNetworkEntry e) =>
    e.url.hasPort && e.url.port != 0 ? '${e.url.host}:${e.url.port}' : e.url.host;

/// The Network list. [entries] are newest first.
class NetworkList extends StatelessWidget {
  /// Creates the list.
  const NetworkList({
    super.key,
    required this.entries,
    required this.place,
    required this.emptyText,
    required this.onOpen,
  });

  /// Requests, newest first.
  final List<LogSpyNetworkEntry> entries;

  /// Where the list is.
  final LsListPlace place;

  /// Shown when [entries] is empty.
  final String emptyText;

  /// Opens a request's detail page.
  final void Function(LogSpyNetworkEntry entry) onOpen;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return LsEmpty(emptyText);
    final t = context.lt;
    final runtime = context.runtime;
    final s = context.ls;
    return LsNewestFirst(
      key: ObjectKey(place),
      entries: entries,
      place: place,
      keyOf: (e) => ValueKey(e.id),
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 16),
      itemBuilder: (context, shown, i) {
        final e = shown[i];
        final color = statusColor(t, e);
        return InkWell(
          onTap: () => onOpen(e),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            decoration: BoxDecoration(
                border: BorderDirectional(
                    bottom: hairline(t), start: BorderSide(color: color, width: 4))),
            padding: const EdgeInsetsDirectional.fromSTEB(10, 8, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(methodText(e),
                              textDirection: TextDirection.ltr,
                              style: TextStyle(
                                  color: t.foreground,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800)),
                          LsPill(statusText(s, e), color: color, mono: true),
                        ],
                      ),
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (e.duration != null)
                            Text(durationLabel(e.duration, s),
                                style: TextStyle(color: t.mutedForeground, fontSize: 12)),
                          Text(
                            formatClock(runtime, e.startTime),
                            textDirection: TextDirection.ltr,
                            style: monoStyle(t, size: 11, color: t.mutedForeground),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  width: double.infinity,
                  child: Text(
                    requestLabel(e),
                    textDirection: TextDirection.ltr,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: monoStyle(t, size: 13),
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  child: Text(
                    requestHost(e),
                    textDirection: TextDirection.ltr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: t.mutedForeground, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
