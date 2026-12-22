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

  List<Widget> _recordingRows(BuildContext context, DateTime started) {
    final t = context.lt;
    final style = TextStyle(color: t.foreground, fontSize: 15, fontWeight: FontWeight.w600);
    return [
      MergeSemantics(
        child: Row(
          children: [
            Container(
              key: const ValueKey('logspy-recording-dot'),
              width: 12,
              height: 12,
              decoration: BoxDecoration(color: t.destructive, shape: BoxShape.circle),
            ),
            const SizedBox(width: 10),
            Text('Recording ', style: style),
            LsElapsed(started, style: style),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: LsAction(
              icon: Icons.cloud_upload_outlined,
              label: 'Save recording',
              onPressed: () => context.ui.openSheet(LogSpySheet.upload),
            ),
          ),
          const SizedBox(width: 8),
          LsAction(icon: Icons.close, label: 'Cancel', onPressed: context.runtime.recorder.stop),
        ],
      ),
    ];
  }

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
        listenable:
            Listenable.merge([runtime.socket.state, runtime.recorder, runtime.changes, store]),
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
          final started = runtime.recorder.startedAt;
          final actions = runtime.actions.names;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MergeSemantics(
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Track this device',
                      style: TextStyle(color: t.foreground, fontSize: 15)),
                  subtitle: Text(
                    runtime.paused
                        ? 'The app has paused capture on this screen.'
                        : 'Console, network, errors and screens are captured while this is on.',
                    style: TextStyle(color: t.mutedForeground, fontSize: 12.5),
                  ),
                  value: runtime.tracking.value,
                  onChanged: runtime.setTracking,
                ),
              ),
              const SizedBox(height: 4),
              if (started == null)
                LsAction(
                  icon: Icons.fiber_manual_record,
                  label: 'Start recording',
                  onPressed: runtime.startRecording,
                )
              else
                ..._recordingRows(context, started),
              const SizedBox(height: 12),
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
              if (started == null) ...[
                const SizedBox(height: 8),
                LsAction(
                  icon: Icons.cloud_upload_outlined,
                  label: canUpload ? 'Upload logs' : 'Upload logs (nothing yet)',
                  onPressed: canUpload ? () => ui.openSheet(LogSpySheet.upload) : null,
                ),
              ],
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 14),
                Semantics(
                  header: true,
                  child: Text(
                    'Actions',
                    style:
                        TextStyle(color: t.accentText, fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
                for (final name in actions) ...[
                  const SizedBox(height: 8),
                  LsAction(
                    icon: Icons.play_arrow,
                    label: name,
                    onPressed: () => runtime.actions.run(
                      name,
                      (text, {bool failed = false}) => ui.toast(text),
                    ),
                  ),
                ],
              ],
              const LastRunRow(),
            ],
          );
        },
      ),
    );
  }
}
