import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../format/text.dart';
import '../model/websocket_entry.dart';
import 'export.dart';
import 'widgets.dart';

const int _preview = 500;

/// The messages of a WebSocket, newest first. A tap copies one.
class WebSocketMessages extends StatelessWidget {
  /// Creates the list.
  const WebSocketMessages(this.entry, {super.key});

  /// The socket.
  final LogSpyWebSocketEntry entry;

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final s = context.ls;
    final messages = entry.messages.toList();
    if (messages.isEmpty) {
      return Text(s.noWebSocketMessages, style: TextStyle(color: t.mutedForeground, fontSize: 13));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final m in messages.reversed)
          InkWell(
            onTap: () => unawaited(copyText(context, m.data, s.messageCopied)),
            child: Semantics(
              label: m.sent ? s.messageSent : s.messageReceived,
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      m.sent ? Icons.arrow_upward : Icons.arrow_downward,
                      size: 16,
                      color: m.sent ? t.success : t.info,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        m.data.length > _preview ? '${cutText(m.data, _preview)}…' : m.data,
                        maxLines: 6,
                        overflow: TextOverflow.ellipsis,
                        style: monoStyle(t, size: 12),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      formatClock(context.runtime, m.time),
                      style: monoStyle(t, size: 11, color: t.mutedForeground),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
