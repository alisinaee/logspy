import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/config.dart';
import '../model/entries.dart';
import '../model/store.dart';
import 'strings.dart';
import 'widgets.dart';

String _levelLabel(LogSpyStrings s, LogSpyLevel l) => switch (l) {
      LogSpyLevel.debug => s.levelDebug,
      LogSpyLevel.log => s.levelLog,
      LogSpyLevel.info => s.levelInfo,
      LogSpyLevel.warn => s.levelWarn,
      LogSpyLevel.error => s.levelError,
    };

String _kindLabel(LogSpyStrings s, LogSpyNetworkKind k) => switch (k) {
      LogSpyNetworkKind.api => s.kindApi,
      LogSpyNetworkKind.image => s.kindImage,
      LogSpyNetworkKind.media => s.kindMedia,
      LogSpyNetworkKind.other => s.kindOther,
    };

/// What the device keeps.
class SettingsSheet extends StatefulWidget {
  /// Creates the sheet.
  const SettingsSheet({super.key});

  @override
  State<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<SettingsSheet> {
  LogSpySettings? _settings;

  void _set(LogSpySettings value) {
    setState(() => _settings = value);
    unawaited(context.runtime.store.updateSettings(value));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final ui = context.ui;
    final strings = context.ls;
    final s = _settings ??= context.runtime.store.settings;
    Widget heading(String text) => Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 2),
          child: Text(
            text,
            style: TextStyle(color: t.accentText, fontSize: 13, fontWeight: FontWeight.w700),
          ),
        );
    return LsSheet(
      title: strings.settings,
      onBack: ui.backToSheet,
      onClose: ui.closeSheet,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(strings.keepLogs, style: TextStyle(color: t.foreground, fontSize: 15)),
            value: s.keepLogs,
            onChanged: (v) => _set(s.copyWith(keepLogs: v)),
          ),
          heading(strings.levelsHeading),
          for (final level in LogSpyLevel.values)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(_levelLabel(strings, level),
                  style: TextStyle(color: t.foreground, fontSize: 15)),
              value: s.levels.contains(level),
              onChanged: (v) {
                final next = {...s.levels};
                if (v ?? false) {
                  next.add(level);
                } else {
                  next.remove(level);
                }
                _set(s.copyWith(levels: next));
              },
            ),
          heading(strings.kindsHeading),
          for (final kind in LogSpyNetworkKind.values)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(_kindLabel(strings, kind),
                  style: TextStyle(color: t.foreground, fontSize: 15)),
              value: s.networkKinds.contains(kind),
              onChanged: (v) {
                final next = {...s.networkKinds};
                if (v ?? false) {
                  next.add(kind);
                } else {
                  next.remove(kind);
                }
                _set(s.copyWith(networkKinds: next));
              },
            ),
          const SizedBox(height: 8),
          Text(
            strings.panelStillGets,
            style: TextStyle(color: t.mutedForeground, fontSize: 12.5),
          ),
        ],
      ),
    );
  }
}
