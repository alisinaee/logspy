import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../capture/network/body_limit.dart';
import '../format/curl.dart';
import '../format/text.dart';
import '../model/entries.dart';
import '../model/websocket_entry.dart';
import 'export.dart';
import 'json_tree.dart';
import 'network_tab.dart';
import 'websocket_messages.dart';
import 'widgets.dart';

const int _maxShown = 200000;

// About one screen of a phone. More than that is in the way of what follows.
String? _beginning(String body) {
  var end = 0;
  for (var line = 0; line < 40 && end < 3000; line++) {
    end = body.indexOf('\n', end) + 1;
    if (end == 0) end = body.length;
  }
  if (end > 3000) end = 3000;
  return body.length - end < 500 ? null : cutText(body, end).trimRight();
}

String _pretty(String body) {
  final s = body.trim();
  if (!(s.startsWith('{') || s.startsWith('['))) return body;
  try {
    return const JsonEncoder.withIndent('  ').convert(jsonDecode(s));
  } catch (_) {
    return body;
  }
}

Object? _decodeJson(String body) {
  final s = body.trim();
  if (!(s.startsWith('{') || s.startsWith('['))) return null;
  try {
    final decoded = jsonDecode(s);
    return (decoded is Map || decoded is List) ? decoded : null;
  } catch (_) {
    return null;
  }
}

Uint8List? _imageBytes(String body) {
  if (!body.startsWith('data:image')) return null;
  final comma = body.indexOf(',');
  if (comma < 0) return null;
  try {
    return base64Decode(body.substring(comma + 1));
  } catch (_) {
    return null;
  }
}

/// Keeps what [_make] returned until it is asked about another text.
class _Once<T> {
  _Once(this._make);

  final T Function(String text) _make;
  String? _text;
  T? _made;

  T call(String text) {
    if (!identical(text, _text)) {
      _made = _make(text);
      _text = text;
    }
    return _made as T;
  }
}

// What the app made the request with.
String _client(String source) => switch (source) {
      'io' => 'HttpClient (dart:io)',
      'dio' => 'Dio',
      'http' => 'package:http',
      'websocket' => 'WebSocket',
      _ => source,
    };

/// One request in full.
class NetworkDetail extends StatefulWidget {
  /// Creates the page.
  const NetworkDetail(
      {super.key, required this.entry, required this.onBack, required this.onClose});

  /// The request.
  final LogSpyNetworkEntry entry;

  /// Back to the list.
  final VoidCallback onBack;

  /// Closes the viewer.
  final VoidCallback onClose;

  @override
  State<NetworkDetail> createState() => _NetworkDetailState();
}

class _NetworkDetailState extends State<NetworkDetail> {
  // Every new log line builds this page again, so a body is formatted and an
  // image decoded only once. New bytes would also make the image blink.
  final _prettyRequest = _Once(_pretty);
  final _prettyResponse = _Once(_pretty);
  final _jsonRequest = _Once(_decodeJson);
  final _jsonResponse = _Once(_decodeJson);
  final _responseImage = _Once(_imageBytes);

  // The cards of long bodies that show all of it, by their titles.
  final Set<String> _whole = {};
  final Set<String> _treeMode = {};
  final Map<String, String> _bodyQueries = {};

  Widget _headers(BuildContext context, List<MapEntry<String, String>> headers) {
    if (headers.isEmpty) return _muted(context, context.ls.noHeaders);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final h in headers) LsKv(h.key, h.value)],
    );
  }

  // The status with what the server said to it.
  String _status(BuildContext context, LogSpyNetworkEntry e) {
    final short = statusText(context.ls, e);
    if (e is LogSpyWebSocketEntry) {
      return e.error != null ? short : '$short ${e.closeReason ?? ''}'.trimRight();
    }
    if (e.isPending || e.status == 0) return short;
    final answer = '${e.status} ${e.statusText}'.trimRight();
    return e.brokeOff ? context.ui.fill(context.ls.failedAfter, {'status': answer}) : answer;
  }

  Widget _copyBody(BuildContext context, String tooltip, String body) => IconButton(
        icon: const Icon(Icons.copy, size: 18),
        tooltip: tooltip,
        onPressed: () => unawaited(copyText(context, body, context.ls.bodyCopied)),
      );

  String _cut(BuildContext context, LogSpyCut cut) {
    final total = cut.total;
    return context.ls.cutBody(
      LogSpyCut.sizeText(cut.kept),
      total == null ? null : LogSpyCut.sizeText(total),
    );
  }

  Widget _bodyTrailing(BuildContext context, String title, String tooltip, String body,
      {required bool isJson}) {
    final s = context.ls;
    final tree = _treeMode.contains(title);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isJson)
          TextButton(
            onPressed: () => setState(() {
              if (tree) {
                _treeMode.remove(title);
              } else {
                _treeMode.add(title);
              }
            }),
            child: Text(tree ? s.jsonRaw : s.jsonTree),
          ),
        _copyBody(context, tooltip, body),
      ],
    );
  }

  Widget _bodyContent(
    BuildContext context,
    String title,
    String shown,
    Object? json,
  ) {
    final t = context.lt;
    final s = context.ls;
    final query = _bodyQueries[title] ?? '';
    final isTree = json != null && _treeMode.contains(title);
    final matchCount = query.trim().isEmpty ? 0 : countBodyMatches(shown, query);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (shown.length > 60 || json != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TextField(
              style: monoStyle(t, size: 12),
              decoration: InputDecoration(
                isDense: true,
                hintText: s.searchBody,
                hintStyle: TextStyle(color: t.mutedForeground, fontSize: 12),
                prefixIcon: Icon(Icons.search, size: 16, color: t.mutedForeground),
                suffixText: query.trim().isEmpty
                    ? null
                    : context.ui.fill(s.bodyMatches, {'count': matchCount}),
                suffixStyle: TextStyle(color: t.mutedForeground, fontSize: 11),
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: BorderSide(color: t.border.withValues(alpha: 0.5)),
                ),
              ),
              onChanged: (value) => setState(() => _bodyQueries[title] = value),
            ),
          ),
        if (isTree)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: JsonTreeView(data: json, query: query),
          )
        else
          _text(context, shown, title),
      ],
    );
  }

  Widget _requestBody(BuildContext context, String body, LogSpyCut? cut) {
    final s = context.ls;
    if (body.isEmpty) {
      return LsCard(
          title: s.requestBody,
          child: _muted(context, cut == null ? s.noRequestBody : _cut(context, cut)));
    }
    final shown = _prettyRequest(body);
    final json = _jsonRequest(body);
    return LsCard(
      title: s.requestBody,
      trailing:
          _bodyTrailing(context, s.requestBody, s.copyRequestBody, shown, isJson: json != null),
      child: cut == null
          ? _bodyContent(context, s.requestBody, shown, json)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: _muted(context, _cut(context, cut)),
                ),
                _bodyContent(context, s.requestBody, shown, json),
              ],
            ),
    );
  }

  Widget _responseBody(BuildContext context, LogSpyNetworkEntry e) {
    final s = context.ls;
    final body = e.responseBody ?? '';
    final cut = e.responseTruncated;
    final reason = cut != null ? _cut(context, cut) : s.terms[e.responseReason] ?? e.responseReason;
    final image = _responseImage(body);
    if (image != null) {
      return LsCard(
        title: s.responseBody,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 240),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Image.memory(
              image,
              fit: BoxFit.contain,
              errorBuilder: (context, error, stack) => _muted(context, s.badImage),
            ),
          ),
        ),
      );
    }
    if (body.isEmpty) {
      return LsCard(
        title: s.responseBody,
        child: _muted(context, reason ?? (e.isPending ? s.waitingForResponse : s.noResponseBody)),
      );
    }
    final shown = _prettyResponse(body);
    final json = _jsonResponse(body);
    return LsCard(
      title: s.responseBody,
      trailing:
          _bodyTrailing(context, s.responseBody, s.copyResponseBody, shown, isJson: json != null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Only a part of the body arrived. An error is above, under General.
          if (e.error == null && reason != null)
            Padding(padding: const EdgeInsets.only(bottom: 6), child: _muted(context, reason)),
          _bodyContent(context, s.responseBody, shown, json),
        ],
      ),
    );
  }

  Widget _muted(BuildContext context, String text) =>
      Text(text, style: TextStyle(color: context.lt.mutedForeground, fontSize: 13));

  Widget _text(BuildContext context, String text, String title) {
    final t = context.lt;
    final beginning = _whole.contains(title) ? null : _beginning(text);
    final shown = beginning ?? cutText(text, _maxShown);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: SelectableText(shown,
              textDirection: TextDirection.ltr, style: monoStyle(t, size: 12)),
        ),
        if (beginning != null)
          TextButton(
            onPressed: () => setState(() => _whole.add(title)),
            child: Text(context.ls.showAll),
          )
        else if (text.length > _maxShown)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: _muted(context, context.ui.fill(context.ls.truncated, {'count': _maxShown})),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final runtime = context.runtime;
    final s = context.ls;
    final embedded = LogSpyScope.of(context).embedded;
    final e = widget.entry;
    final socket = e is LogSpyWebSocketEntry;
    final requestBody = e.requestBody ?? '';
    return Column(
      children: [
        Container(
          decoration: BoxDecoration(border: Border(bottom: hairline(t))),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              IconButton(
                  icon: const Icon(Icons.arrow_back),
                  tooltip: s.backToRequests,
                  onPressed: widget.onBack),
              Expanded(
                child: Text(
                  '${methodText(e)} ${requestLabel(e)}',
                  textDirection: TextDirection.ltr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: monoStyle(t, size: 13.5, weight: FontWeight.w700),
                ),
              ),
              if (!embedded)
                IconButton(
                    icon: const Icon(Icons.close), tooltip: s.close, onPressed: widget.onClose),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.only(top: 6, bottom: MediaQuery.paddingOf(context).bottom + 16),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.terminal, size: 18),
                      label: Text(s.copyCurl),
                      onPressed: () => unawaited(copyText(context, buildCurl(e), s.curlCopied)),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.copy_all, size: 18),
                      label: Text(s.copyRequest),
                      onPressed: () =>
                          unawaited(copyText(context, describeRequest(e), s.requestCopied)),
                    ),
                  ],
                ),
              ),
              LsCard(
                title: s.general,
                child: Column(
                  children: [
                    LsKv(s.url, e.url.toString()),
                    LsKv(s.method, methodText(e)),
                    LsKv(s.status, _status(context, e), valueColor: statusColor(t, e)),
                    if (e.duration != null)
                      LsKv(s.timeTaken, durationLabel(e.duration, s), code: false),
                    LsKv(s.started, formatClock(runtime, e.startTime)),
                    LsKv(s.kind, s.terms[e.kind.name] ?? kindLabel(s, e.kind), code: false),
                    LsKv(s.madeBy, _client(e.source)),
                    if (e.error != null) LsKv(s.error, e.error!, valueColor: t.destructive),
                  ],
                ),
              ),
              // What one opens the page for comes first. A card without
              // anything in it shows only where one would look for it.
              if (e is LogSpyWebSocketEntry)
                LsCard(title: s.messagesTitle, child: WebSocketMessages(e))
              else if (e.error == null || (e.responseBody ?? '').isNotEmpty)
                _responseBody(context, e),
              if (requestBody.isNotEmpty || const {'POST', 'PUT', 'PATCH'}.contains(e.method))
                _requestBody(context, requestBody, e.requestTruncated),
              if (e.responseHeaders.isNotEmpty || (e.status > 0 && !socket))
                LsCard(title: s.responseHeaders, child: _headers(context, e.responseHeaders)),
              if (e.requestHeaders.isNotEmpty)
                LsCard(title: s.requestHeaders, child: _headers(context, e.requestHeaders)),
            ],
          ),
        ),
      ],
    );
  }
}
