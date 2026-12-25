import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'export.dart';
import 'widgets.dart';

/// Uploads the recording buffer with a title and a required note.
class UploadSheet extends StatefulWidget {
  /// Creates the sheet.
  const UploadSheet({super.key});

  @override
  State<UploadSheet> createState() => _UploadSheetState();
}

class _UploadSheetState extends State<UploadSheet> {
  TextEditingController? _title;
  final TextEditingController _note = TextEditingController();
  bool _busy = false;
  bool _triedBlank = false;
  String? _error;
  String? _done;

  @override
  void dispose() {
    _title?.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _upload() async {
    final runtime = context.runtime;
    final ui = context.ui;
    final s = context.ls;
    final note = _note.text.trim();
    if (note.isEmpty) {
      setState(() {
        _triedBlank = true;
        _error = null;
      });
      return;
    }
    final title = _title!.text.trim();
    setState(() {
      _busy = true;
      _error = null;
      _triedBlank = false;
    });
    String? done, failed;
    try {
      final count = await runtime.recorder.upload(
        title: title.isEmpty ? s.recordingTitle : title,
        note: note,
      );
      done = ui.fill(s.uploaded, {'count': count});
    } catch (error) {
      failed = ui.fill(s.uploadFailed, {'error': plainError(error)});
    }
    // Without the sheet nothing else tells how it ended.
    if (!mounted) return ui.toast(done ?? failed!);
    setState(() {
      _busy = false;
      _done = done;
      _error = failed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final runtime = context.runtime;
    final ui = context.ui;
    final s = context.ls;
    final padding = MediaQuery.paddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final compact = MediaQuery.sizeOf(context).height - padding.top - keyboard < 280;
    _title ??= TextEditingController(
      text: '${s.recordingTitle} ${formatHourMinute(runtime, DateTime.now())}',
    );
    InputDecoration decoration(String label, {String? error, String? hint}) => InputDecoration(
          labelText: label,
          hintText: hint,
          errorText: error,
          isDense: compact,
          filled: true,
          fillColor: t.muted,
          labelStyle: TextStyle(color: t.mutedForeground),
          hintStyle: TextStyle(color: t.mutedForeground),
          errorStyle: TextStyle(color: t.destructive),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(corner(t, 10)),
            borderSide: BorderSide(color: t.border.withValues(alpha: 0.4)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(corner(t, 10)),
            borderSide: BorderSide(color: t.border.withValues(alpha: 0.4)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(corner(t, 10)),
            borderSide: BorderSide(color: t.accentText),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(corner(t, 10)),
            borderSide: BorderSide(color: t.destructive),
          ),
          focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(corner(t, 10)),
            borderSide: BorderSide(color: t.destructive),
          ),
        );
    final done = _done;
    return LsSheet(
      title: s.uploadLogs,
      onBack: ui.backToSheet,
      onClose: ui.closeSheet,
      child: done != null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.check_circle, color: t.success),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(done,
                          style: TextStyle(
                              color: t.foreground, fontSize: 16, fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                LsAction(icon: Icons.done, label: s.done, primary: true, onPressed: ui.closeSheet),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _title,
                  enabled: !_busy,
                  style: TextStyle(color: t.foreground),
                  textInputAction: TextInputAction.next,
                  decoration: decoration(s.titleLabel),
                ),
                SizedBox(height: compact ? 8 : 12),
                TextField(
                  controller: _note,
                  enabled: !_busy,
                  minLines: compact ? 1 : 3,
                  maxLines: compact ? 3 : 6,
                  style: TextStyle(color: t.foreground),
                  keyboardType: TextInputType.multiline,
                  decoration: decoration(
                    s.noteLabel,
                    hint: s.noteHint,
                    error: _triedBlank ? s.noteRequired : null,
                  ),
                  onChanged: (_) {
                    if (_triedBlank && _note.text.trim().isNotEmpty) {
                      setState(() => _triedBlank = false);
                    }
                  },
                ),
                if (_error != null) ...[
                  SizedBox(height: compact ? 8 : 12),
                  Text(_error!, style: TextStyle(color: t.destructive, fontSize: 13.5)),
                  Text(
                    s.stillOnDevice,
                    style: TextStyle(color: t.mutedForeground, fontSize: 12.5),
                  ),
                ],
                SizedBox(height: compact ? 10 : 16),
                FilledButton(
                  onPressed: _busy ? null : () => unawaited(_upload()),
                  child: _busy
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: t.mutedForeground),
                            ),
                            const SizedBox(width: 10),
                            Flexible(child: Text(s.uploading)),
                          ],
                        )
                      : Text(s.upload),
                ),
              ],
            ),
    );
  }
}
