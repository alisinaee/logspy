import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/version.dart';
import '../transport/socket.dart';
import 'last_run_row.dart';
import 'widgets.dart';

/// Connection status, the debug link and shortcuts to the other screens.
class ConnectionSheet extends StatefulWidget {
  /// Creates the sheet.
  const ConnectionSheet({super.key});

  @override
  State<ConnectionSheet> createState() => _ConnectionSheetState();
}

class _ConnectionSheetState extends State<ConnectionSheet> {
  bool? _keep;

  String _status(LogSpyConnection state, String server) => switch (state) {
        LogSpyConnection.online => 'Connected to $server',
        LogSpyConnection.connecting => 'Connecting…',
        LogSpyConnection.offline => 'Offline, retrying',
        LogSpyConnection.off => 'LOGSPY is not connected',
      };

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final runtime = context.runtime;
    final ui = context.ui;
    final store = runtime.store;
    return LsSheet(
      title: 'LOGSPY',
      onClose: ui.closeSheet,
      child: ListenableBuilder(
        listenable: Listenable.merge([runtime.socket.state, runtime.recorder, store]),
        builder: (context, _) {
          final state = runtime.socket.state.value;
          final color = switch (state) {
            LogSpyConnection.online => t.success,
            LogSpyConnection.connecting => t.warning,
            LogSpyConnection.offline => t.destructive,
            LogSpyConnection.off => t.mutedForeground,
          };
          final link = runtime.debugLink;
          final canUpload = runtime.recorder.hasUploadable;
          final keep = _keep ?? store.settings.keepLogs;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _status(state, runtime.endpoints.server),
                      style:
                          TextStyle(color: t.foreground, fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              LsKv('Project', runtime.config.project),
              LsKv('Room', runtime.socket.room?.address ?? 'Not created yet'),
              LsKv('LOGSPY', logspyVersion),
              const SizedBox(height: 8),
              LsAction(
                icon: Icons.link,
                label: 'Copy debug link',
                onPressed: link == null
                    ? null
                    : () => unawaited(copyText(context, link, 'Debug link copied')),
              ),
              MergeSemantics(
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Keep logs on this device',
                      style: TextStyle(color: t.foreground, fontSize: 15)),
                  subtitle: Text(
                    'Needed for the viewer and for uploads.',
                    style: TextStyle(color: t.mutedForeground, fontSize: 12.5),
                  ),
                  value: keep,
                  onChanged: (value) {
                    setState(() => _keep = value);
                    unawaited(store.updateSettings(store.settings.copyWith(keepLogs: value)));
                  },
                ),
              ),
              const SizedBox(height: 4),
              LsAction(
                  icon: Icons.terminal,
                  label: 'View logs',
                  primary: true,
                  onPressed: ui.openViewer),
              const SizedBox(height: 8),
              LsAction(
                icon: Icons.tune,
                label: 'Settings',
                onPressed: () => ui.openSheet(LogSpySheet.settings),
              ),
              const SizedBox(height: 8),
              LsAction(
                icon: Icons.cloud_upload_outlined,
                label: canUpload ? 'Upload logs' : 'Upload logs (nothing yet)',
                onPressed: canUpload ? () => ui.openSheet(LogSpySheet.upload) : null,
              ),
              const LastRunRow(),
            ],
          );
        },
      ),
    );
  }
}
