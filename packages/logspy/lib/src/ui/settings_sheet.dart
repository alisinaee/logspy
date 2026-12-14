import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/config.dart';
import '../model/entries.dart';
import '../model/store.dart';
import 'widgets.dart';

String _levelLabel(LogSpyLevel l) => switch (l) {
      LogSpyLevel.debug => 'Debug',
      LogSpyLevel.log => 'Log',
      LogSpyLevel.info => 'Info',
      LogSpyLevel.warn => 'Warning',
      LogSpyLevel.error => 'Error',
    };

String _kindLabel(LogSpyNetworkKind k) => switch (k) {
      LogSpyNetworkKind.api => 'API calls (JSON, text, forms)',
      LogSpyNetworkKind.image => 'Images',
      LogSpyNetworkKind.media => 'Audio, video and fonts',
      LogSpyNetworkKind.other => 'Everything else',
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
    final s = _settings ??= context.runtime.store.settings;
    Widget heading(String text) => Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 2),
          child: Text(
            text,
            style: TextStyle(color: t.accentText, fontSize: 13, fontWeight: FontWeight.w700),
          ),
        );
    return LsSheet(
      title: 'Settings',
      onClose: ui.closeSheet,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Keep logs on this device',
                style: TextStyle(color: t.foreground, fontSize: 15)),
            value: s.keepLogs,
            onChanged: (v) => _set(s.copyWith(keepLogs: v)),
          ),
          heading('Console levels to keep'),
          for (final level in LogSpyLevel.values)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(_levelLabel(level), style: TextStyle(color: t.foreground, fontSize: 15)),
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
          heading('Request kinds to keep'),
          for (final kind in LogSpyNetworkKind.values)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(_kindLabel(kind), style: TextStyle(color: t.foreground, fontSize: 15)),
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
            'The web panel still gets everything while connected.',
            style: TextStyle(color: t.mutedForeground, fontSize: 12.5),
          ),
        ],
      ),
    );
  }
}
