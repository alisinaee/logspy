import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/version.dart';
import '../transport/socket.dart';
import 'customization.dart';
import 'last_run_row.dart';
import 'strings.dart';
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

  String _status(LogSpyStrings s, LogSpyConnection state, String server) => switch (state) {
        LogSpyConnection.online => context.ui.fill(s.connectedTo, {'server': server}),
        LogSpyConnection.connecting => s.connecting,
        LogSpyConnection.offline => s.offlineRetrying,
        LogSpyConnection.off => s.notConnected,
      };

  // Closes the sheet first: the item may open a page of the app.
  Future<void> _runItem(LogSpyMenuItem item) async {
    final runtime = context.runtime;
    final ui = context.ui;
    final failed = context.ls.actionFailed;
    ui.closeSheet();
    try {
      await item.onTap();
    } catch (error) {
      reportUiError(runtime, 'Menu item "${item.label}"', error);
      ui.toast(ui.fill(failed, {'name': item.label, 'error': plainError(error)}));
    }
  }

  List<Widget> _recordingRows(BuildContext context, DateTime started) {
    final t = context.lt;
    final s = context.ls;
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
            Flexible(child: Text(s.recording, style: style)),
            Directionality(
              textDirection: TextDirection.ltr,
              child: LsElapsed(started, style: style),
            ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: LsAction(
              icon: Icons.cloud_upload_outlined,
              label: s.saveRecording,
              onPressed: () => context.ui.openSheet(LogSpySheet.upload),
            ),
          ),
          const SizedBox(width: 8),
          LsAction(icon: Icons.close, label: s.cancel, onPressed: context.runtime.recorder.stop),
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
    final s = context.ls;
    final look = context.look;
    // Without a server there is nothing to record for, link to or upload to.
    final hasServer = runtime.endpoints.hasServer;
    bool shows(LogSpyBuiltInItem item) => !look.hiddenMenuItems.contains(item);
    return LsSheet(
      title: look.title ?? 'LOGSPY',
      leading: logoBox(look.logo),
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
              if (runtime.trying)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    s.tryingDraft,
                    style: TextStyle(color: t.warning, fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                ),
              if (shows(LogSpyBuiltInItem.tracking))
                MergeSemantics(
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.trackDevice, style: TextStyle(color: t.foreground, fontSize: 15)),
                    subtitle: Text(
                      runtime.paused ? s.trackingPaused : s.trackingHint,
                      style: TextStyle(color: t.mutedForeground, fontSize: 12.5),
                    ),
                    value: runtime.tracking.value,
                    onChanged: runtime.setTracking,
                  ),
                ),
              if (shows(LogSpyBuiltInItem.recording) && (hasServer || started != null)) ...[
                const SizedBox(height: 4),
                if (started == null)
                  LsAction(
                    icon: Icons.fiber_manual_record,
                    label: s.startRecording,
                    onPressed: runtime.startRecording,
                  )
                else
                  ..._recordingRows(context, started),
              ],
              const SizedBox(height: 12),
              if (shows(LogSpyBuiltInItem.status))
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
                        hasServer ? _status(s, state, runtime.endpoints.server) : s.onDeviceOnly,
                        style: TextStyle(
                            color: t.foreground, fontSize: 16, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              if (!hasServer && shows(LogSpyBuiltInItem.status)) ...[
                const SizedBox(height: 4),
                Text(
                  s.onDeviceOnlyHint,
                  style: TextStyle(color: t.mutedForeground, fontSize: 12.5),
                ),
              ],
              if (shows(LogSpyBuiltInItem.details)) ...[
                const SizedBox(height: 10),
                LsKv(s.project, runtime.config.project),
                if (hasServer)
                  LsKv(s.room, runtime.socket.room?.address ?? s.roomNotCreated,
                      code: runtime.socket.room != null),
                LsKv(s.version, logspyVersion),
              ],
              if (hasServer && shows(LogSpyBuiltInItem.debugLink)) ...[
                const SizedBox(height: 8),
                LsAction(
                  icon: Icons.link,
                  label: s.copyDebugLink,
                  onPressed: link == null
                      ? null
                      : () => unawaited(copyText(context, link, s.debugLinkCopied)),
                ),
              ],
              if (shows(LogSpyBuiltInItem.keepLogs))
                MergeSemantics(
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.keepLogs, style: TextStyle(color: t.foreground, fontSize: 15)),
                    subtitle: Text(
                      s.keepLogsHint,
                      style: TextStyle(color: t.mutedForeground, fontSize: 12.5),
                    ),
                    value: keep,
                    onChanged: (value) {
                      setState(() => _keep = value);
                      unawaited(store.updateSettings(store.settings.copyWith(keepLogs: value)));
                    },
                  ),
                ),
              if (shows(LogSpyBuiltInItem.viewLogs)) ...[
                if (store.errors.isNotEmpty &&
                    (look.tabs == null ||
                        look.tabs!.isEmpty ||
                        look.tabs!
                            .any((tab) => !tab.isCustom && tab.id == LogSpyTab.errors.id))) ...[
                  const SizedBox(height: 4),
                  LsAction(
                    icon: Icons.error_outline,
                    destructive: store.unseenErrorCount > 0,
                    label: () {
                      final unseen = store.unseenErrorCount;
                      if (unseen > 0) {
                        return unseen == 1
                            ? s.viewNewErrorsOne
                            : ui.fill(s.viewNewErrorsMany, {'count': unseen});
                      }
                      final total = store.errors.length;
                      return total == 1
                          ? s.viewErrorsOne
                          : ui.fill(s.viewErrorsMany, {'count': total});
                    }(),
                    onPressed: () => ui.openViewerAt(LogSpyTab.errors),
                  ),
                  const SizedBox(height: 8),
                ] else
                  const SizedBox(height: 4),
                LsAction(
                    icon: Icons.terminal,
                    label: s.viewLogs,
                    primary: true,
                    onPressed: ui.openViewer),
              ],
              if (shows(LogSpyBuiltInItem.settings) ||
                  (hasServer && runtime.config.allowReports)) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (shows(LogSpyBuiltInItem.settings))
                      Expanded(
                        child: LsAction(
                          icon: Icons.tune,
                          label: s.settings,
                          onPressed: () => ui.openSheet(LogSpySheet.settings),
                        ),
                      ),
                    if (shows(LogSpyBuiltInItem.settings) &&
                        hasServer &&
                        runtime.config.allowReports)
                      const SizedBox(width: 8),
                    if (hasServer && runtime.config.allowReports)
                      Expanded(
                        child: LsAction(
                          key: const ValueKey('logspy-open-report-issue'),
                          icon: Icons.add_a_photo_outlined,
                          label: s.reportIssue,
                          onPressed: () => ui.openSheet(LogSpySheet.reportIssue),
                        ),
                      ),
                  ],
                ),
              ],
              if (hasServer && started == null && shows(LogSpyBuiltInItem.upload)) ...[
                const SizedBox(height: 8),
                LsAction(
                  icon: Icons.cloud_upload_outlined,
                  label: canUpload ? s.uploadLogs : s.uploadLogsNothing,
                  onPressed: canUpload ? () => ui.openSheet(LogSpySheet.upload) : null,
                ),
              ],
              if (actions.isNotEmpty && shows(LogSpyBuiltInItem.actions)) ...[
                const SizedBox(height: 14),
                Semantics(
                  header: true,
                  child: Text(
                    s.actions,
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
                      strings: s,
                    ),
                  ),
                ],
              ],
              const LastRunRow(),
              if (look.menuItems.isNotEmpty) ...[
                const SizedBox(height: 6),
                for (final item in look.menuItems) ...[
                  const SizedBox(height: 8),
                  LsAction(
                    icon: item.icon,
                    label: item.label,
                    onPressed: () => unawaited(_runItem(item)),
                  ),
                ],
              ],
            ],
          );
        },
      ),
    );
  }
}
