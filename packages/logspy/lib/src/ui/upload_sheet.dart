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
    try {
      final count = await runtime.recorder.upload(
        title: title.isEmpty ? 'Recording' : title,
        note: note,
      );
      runtime.recorder.clear();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _done = 'Uploaded $count items';
      });
      ui.toast('Uploaded $count items');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = plainError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final runtime = context.runtime;
    final ui = context.ui;
    _title ??= TextEditingController(
      text: 'Recording ${formatHourMinute(runtime, DateTime.now())}',
    );
    InputDecoration decoration(String label, {String? error, String? hint}) => InputDecoration(
          labelText: label,
          hintText: hint,
          errorText: error,
          filled: true,
          fillColor: t.muted,
          labelStyle: TextStyle(color: t.mutedForeground),
          hintStyle: TextStyle(color: t.mutedForeground),
          errorStyle: TextStyle(color: t.destructive),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: t.border.withValues(alpha: 0.4)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: t.border.withValues(alpha: 0.4)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: t.accentText),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: t.destructive),
          ),
          focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: t.destructive),
          ),
        );
    final done = _done;
    return LsSheet(
      title: 'Upload logs',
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
                LsAction(icon: Icons.done, label: 'Done', primary: true, onPressed: ui.closeSheet),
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
                  decoration: decoration('Title'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _note,
                  enabled: !_busy,
                  minLines: 3,
                  maxLines: 6,
                  style: TextStyle(color: t.foreground),
                  keyboardType: TextInputType.multiline,
                  decoration: decoration(
                    'Note',
                    hint: 'What should others look for?',
                    error: _triedBlank ? 'Add a note so others know what to look for.' : null,
                  ),
                  onChanged: (_) {
                    if (_triedBlank && _note.text.trim().isNotEmpty) {
                      setState(() => _triedBlank = false);
                    }
                  },
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: TextStyle(color: t.destructive, fontSize: 13.5)),
                  Text(
                    'Your logs are still on the device. Try again.',
                    style: TextStyle(color: t.mutedForeground, fontSize: 12.5),
                  ),
                ],
                const SizedBox(height: 16),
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
                            const Text('Uploading…'),
                          ],
                        )
                      : const Text('Upload'),
                ),
              ],
            ),
    );
  }
}
