import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'export.dart';
import 'widgets.dart';

/// "Logs from the last run", with Upload and Discard. Empty when there are
/// none.
class LastRunRow extends StatefulWidget {
  /// Creates the row.
  const LastRunRow({super.key});

  @override
  State<LastRunRow> createState() => _LastRunRowState();
}

class _LastRunRowState extends State<LastRunRow> {
  bool _busy = false;

  Future<void> _upload() async {
    final ui = context.ui;
    final s = context.ls;
    final keeper = context.runtime.lastRun!;
    final error = keeper.lastRun?.endedWithError ?? false;
    setState(() => _busy = true);
    try {
      await keeper.upload(
        note:
            error ? 'Logs from the last run, which ended with an error' : 'Logs from the last run',
      );
      ui.toast(s.lastRunUploaded);
    } catch (failure) {
      ui.toast(ui.fill(s.lastRunFailed, {'error': plainError(failure)}));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final keeper = context.runtime.lastRun;
    if (keeper == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: keeper,
      builder: (context, _) {
        final run = keeper.lastRun;
        if (run == null) return const SizedBox.shrink();
        final t = context.lt;
        final s = context.ls;
        final time = formatDateTime(context.runtime, run.endedAt);
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(s.lastRunTitle, style: TextStyle(color: t.foreground, fontSize: 15)),
                  Text(
                    context.ui.fill(s.lastRunDetail, {'time': time, 'count': run.itemCount}),
                    style: TextStyle(color: t.mutedForeground, fontSize: 12),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (context.runtime.endpoints.hasServer)
                    TextButton(
                      onPressed: _busy ? null : () => unawaited(_upload()),
                      child: Text(_busy ? s.uploading : s.lastRunUpload),
                    ),
                  TextButton(
                    onPressed: _busy ? null : () => unawaited(keeper.discard()),
                    child: Text(s.lastRunDiscard),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
