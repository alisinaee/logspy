import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../format/curl.dart';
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

Uint8List? _imageBytes(String? body) {
  if (body == null || !body.startsWith('data:image')) return null;
  final comma = body.indexOf(',');
  if (comma < 0) return null;
  try {
    return base64Decode(body.substring(comma + 1));
  } catch (_) {
    return null;
  }
}

/// One request in full.
class NetworkDetail extends StatelessWidget {
  /// Creates the page.
  const NetworkDetail(
      {super.key, required this.entry, required this.onBack, required this.onClose});

  /// The request.
  final LogSpyNetworkEntry entry;

  /// Back to the list.
  final VoidCallback onBack;

  /// Closes the viewer.
  final VoidCallback onClose;

  Widget _headers(BuildContext context, List<MapEntry<String, String>> headers) {
    if (headers.isEmpty) return _muted(context, 'No headers captured.');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final h in headers) LsKv(h.key, h.value)],
    );
  }

  Widget _muted(BuildContext context, String text) =>
      Text(text, style: TextStyle(color: context.lt.mutedForeground, fontSize: 13));

  Widget _text(BuildContext context, String text) {
    final t = context.lt;
    final shown = text.length > _maxShown ? text.substring(0, _maxShown) : text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SelectableText(shown, style: monoStyle(t, size: 12)),
        if (text.length > _maxShown)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: _muted(context,
                'Showing the first $_maxShown characters. Copy the request to get all of it.'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final runtime = context.runtime;
    final e = entry;
    final color = statusColor(t, e);
    final reqBody = e.requestBody ?? '';
    final resBody = e.responseBody ?? '';
    final image = _imageBytes(e.responseBody);
    return Column(
      children: [
        Container(
          decoration: BoxDecoration(border: Border(bottom: hairline(t))),
          padding: const EdgeInsets.only(left: 4, right: 4),
          child: Row(
            children: [
              IconButton(
                  icon: const Icon(Icons.arrow_back),
                  tooltip: 'Back to requests',
                  onPressed: onBack),
              Expanded(
                child: Text(
                  '${e.method} ${requestPath(e)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: monoStyle(t, size: 13.5, weight: FontWeight.w700),
                ),
              ),
              IconButton(icon: const Icon(Icons.close), tooltip: 'Close', onPressed: onClose),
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
                      label: const Text('Copy cURL'),
                      onPressed: () => unawaited(copyText(context, buildCurl(e), 'cURL copied')),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.copy_all, size: 18),
                      label: const Text('Copy request and response'),
                      onPressed: () => unawaited(
                          copyText(context, describeRequest(e), 'Request and response copied')),
                    ),
                  ],
                ),
              ),
              LsCard(
                title: 'General',
                child: Column(
                  children: [
                    LsKv('URL', e.url.toString()),
                    LsKv('Method', e.method),
                    LsKv('Status',
                        '${statusLabel(e)}${e.statusText.isEmpty || !e.isDone ? '' : ' ${e.statusText}'}',
                        valueColor: color),
                    if (e.duration != null) LsKv('Time taken', durationLabel(e.duration)),
                    LsKv('Started', formatClock(runtime, e.startTime)),
                    LsKv('Kind', e.kind.name),
                    LsKv('Made by', e.source),
                    if (e.error != null) LsKv('Error', e.error!, valueColor: t.destructive),
                  ],
                ),
              ),
              if (e is LogSpyWebSocketEntry) LsCard(title: 'Messages', child: WebSocketMessages(e)),
              LsCard(title: 'Request headers', child: _headers(context, e.requestHeaders)),
              LsCard(
                title: 'Request body',
                child: reqBody.isEmpty
                    ? _muted(context, 'No request body.')
                    : _text(context, _pretty(reqBody)),
              ),
              LsCard(title: 'Response headers', child: _headers(context, e.responseHeaders)),
              LsCard(
                title: 'Response body',
                child: image != null
                    ? ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 240),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Image.memory(
                            image,
                            fit: BoxFit.contain,
                            errorBuilder: (context, error, stack) =>
                                _muted(context, 'This image could not be shown.'),
                          ),
                        ),
                      )
                    : resBody.isEmpty
                        ? _muted(
                            context,
                            e.responseReason ??
                                (e.isDone ? 'No response body.' : 'Waiting for the response.'),
                          )
                        : _text(context, _pretty(resBody)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
