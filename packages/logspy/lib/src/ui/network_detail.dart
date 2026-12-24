import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../format/curl.dart';
import '../format/text.dart';
import '../model/entries.dart';
import '../model/websocket_entry.dart';
import 'export.dart';
import 'network_tab.dart';
import 'websocket_messages.dart';
import 'widgets.dart';

const int _maxShown = 200000;

String _pretty(String body) {
  final s = body.trim();
  if (!(s.startsWith('{') || s.startsWith('['))) return body;
  try {
    return const JsonEncoder.withIndent('  ').convert(jsonDecode(s));
  } catch (_) {
    return body;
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
  final _responseImage = _Once(_imageBytes);

  Widget _headers(BuildContext context, List<MapEntry<String, String>> headers) {
    if (headers.isEmpty) return _muted(context, context.ls.noHeaders);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final h in headers) LsKv(h.key, h.value)],
    );
  }

  // The short text, and what the server said with it.
  String _status(BuildContext context, LogSpyNetworkEntry e) {
    final said = switch (e) {
      LogSpyWebSocketEntry() => e.closeReason ?? '',
      _ => e.isPending ? '' : e.statusText,
    };
    return '${statusText(context.ls, e)} $said'.trimRight();
  }

  Widget _muted(BuildContext context, String text) =>
      Text(text, style: TextStyle(color: context.lt.mutedForeground, fontSize: 13));

  Widget _text(BuildContext context, String text) {
    final t = context.lt;
    final shown = cutText(text, _maxShown);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: SelectableText(shown,
              textDirection: TextDirection.ltr, style: monoStyle(t, size: 12)),
        ),
        if (text.length > _maxShown)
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
    final color = statusColor(t, e);
    final reqBody = e.requestBody ?? '';
    final resBody = e.responseBody ?? '';
    final image = _responseImage(resBody);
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
                  '${methodText(e)} ${requestPath(e)}',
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
                    LsKv(s.status, _status(context, e), valueColor: color),
                    if (e.duration != null)
                      LsKv(s.timeTaken, durationLabel(e.duration, s), code: false),
                    LsKv(s.started, formatClock(runtime, e.startTime)),
                    LsKv(s.kind, s.terms[e.kind.name] ?? e.kind.name, code: false),
                    LsKv(s.madeBy, e.source),
                    if (e.error != null) LsKv(s.error, e.error!, valueColor: t.destructive),
                  ],
                ),
              ),
              if (e is LogSpyWebSocketEntry)
                LsCard(title: s.messagesTitle, child: WebSocketMessages(e)),
              LsCard(title: s.requestHeaders, child: _headers(context, e.requestHeaders)),
              LsCard(
                title: s.requestBody,
                child: reqBody.isEmpty
                    ? _muted(context, s.noRequestBody)
                    : _text(context, _prettyRequest(reqBody)),
              ),
              LsCard(title: s.responseHeaders, child: _headers(context, e.responseHeaders)),
              LsCard(
                title: s.responseBody,
                child: image != null
                    ? ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 240),
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Image.memory(
                            image,
                            fit: BoxFit.contain,
                            errorBuilder: (context, error, stack) => _muted(context, s.badImage),
                          ),
                        ),
                      )
                    : resBody.isEmpty
                        ? _muted(
                            context,
                            s.terms[e.responseReason] ??
                                e.responseReason ??
                                (e.isDone ? s.noResponseBody : s.waitingForResponse),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // Only a part of the body arrived.
                              if (e.error == null && e.responseReason != null)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: _muted(
                                      context, s.terms[e.responseReason] ?? e.responseReason!),
                                ),
                              _text(context, _prettyResponse(resBody)),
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
