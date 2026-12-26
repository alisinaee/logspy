import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

/// Drawing tool inside [IssueReportSheet].
enum ScreenshotTool {
  /// Freehand red annotation stroke.
  pen,

  /// Red rectangle highlight.
  box,

  /// Solid dark redaction mask.
  mask,
}

enum _IssueSeverity { low, medium, high, critical }

/// One normalized annotation drawn on top of a screenshot (`0..1` coordinates).
class ScreenshotAnnotation {
  /// Creates a freehand stroke annotation.
  ScreenshotAnnotation.pen(this.points)
      : tool = ScreenshotTool.pen,
        rect = null;

  /// Creates a rectangle highlight or mask annotation.
  ScreenshotAnnotation.rect(this.tool, this.rect) : points = const [];

  /// Which drawing tool created this annotation.
  final ScreenshotTool tool;

  /// Normalized stroke points for [ScreenshotTool.pen].
  final List<Offset> points;

  /// Normalized rectangle for [ScreenshotTool.box] or [ScreenshotTool.mask].
  final Rect? rect;
}

/// Flattens [annotations] onto [basePng] and returns the resulting PNG bytes.
Future<Uint8List> composeAnnotatedPng(
  Uint8List basePng,
  List<ScreenshotAnnotation> annotations,
) async {
  if (annotations.isEmpty) return basePng;
  final codec = await ui.instantiateImageCodec(basePng);
  final frame = await codec.getNextFrame();
  final base = frame.image;
  try {
    final w = base.width.toDouble();
    final h = base.height.toDouble();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, w, h));
    canvas.drawImage(base, Offset.zero, Paint());
    _paintAnnotations(canvas, Size(w, h), annotations, scale: math.max(1.0, w / 360.0));
    final picture = recorder.endRecording();
    final out = await picture.toImage(base.width, base.height);
    picture.dispose();
    try {
      final data = await out.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return basePng;
      return data.buffer.asUint8List();
    } finally {
      out.dispose();
    }
  } finally {
    base.dispose();
  }
}

void _paintAnnotations(
  Canvas canvas,
  Size size,
  List<ScreenshotAnnotation> annotations, {
  double scale = 1.0,
}) {
  final penPaint = Paint()
    ..color = const Color(0xFFEF4444)
    ..strokeWidth = 3.0 * scale
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..style = PaintingStyle.stroke;
  final boxPaint = Paint()
    ..color = const Color(0xFFEF4444)
    ..strokeWidth = 3.0 * scale
    ..style = PaintingStyle.stroke;
  final maskPaint = Paint()
    ..color = const Color(0xFF0A0C12)
    ..style = PaintingStyle.fill;

  for (final item in annotations) {
    switch (item.tool) {
      case ScreenshotTool.pen:
        if (item.points.length == 1) {
          final p = Offset(item.points.first.dx * size.width, item.points.first.dy * size.height);
          canvas.drawCircle(p, 1.5 * scale, Paint()..color = const Color(0xFFEF4444));
        } else if (item.points.length > 1) {
          final path = Path()
            ..moveTo(item.points.first.dx * size.width, item.points.first.dy * size.height);
          for (var i = 1; i < item.points.length; i++) {
            path.lineTo(item.points[i].dx * size.width, item.points[i].dy * size.height);
          }
          canvas.drawPath(path, penPaint);
        }
      case ScreenshotTool.box:
        final r = item.rect;
        if (r != null) {
          final scaled = Rect.fromLTRB(
            r.left * size.width,
            r.top * size.height,
            r.right * size.width,
            r.bottom * size.height,
          );
          canvas.drawRect(scaled, boxPaint);
        }
      case ScreenshotTool.mask:
        final r = item.rect;
        if (r != null) {
          final scaled = Rect.fromLTRB(
            r.left * size.width,
            r.top * size.height,
            r.right * size.width,
            r.bottom * size.height,
          );
          canvas.drawRect(scaled, maskPaint);
        }
    }
  }
}

/// Mobile sheet to capture, annotate, mask, and upload an issue screenshot.
class IssueReportSheet extends StatefulWidget {
  /// Creates the sheet.
  const IssueReportSheet({super.key});

  @override
  State<IssueReportSheet> createState() => _IssueReportSheetState();
}

class _IssueReportSheetState extends State<IssueReportSheet> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _note = TextEditingController();
  final List<ScreenshotAnnotation> _annotations = [];

  _IssueSeverity _severity = _IssueSeverity.medium;
  ScreenshotTool _tool = ScreenshotTool.box;
  bool _includeScreenshot = true;
  bool _capturing = false;
  bool _sending = false;
  Uint8List? _basePng;
  String? _error;
  List<Offset>? _activeStroke;
  Offset? _dragStart;
  Offset? _dragCurrent;

  @override
  void initState() {
    super.initState();
    final runtime = LogSpyScope.read(context).runtime;
    final pendingTitle = runtime.pendingIssueTitle;
    final pendingNote = runtime.pendingIssueNote;
    runtime.pendingIssueTitle = null;
    runtime.pendingIssueNote = null;
    if (pendingTitle != null && pendingTitle.trim().isNotEmpty) {
      _title.text = pendingTitle.trim();
    } else if (runtime.store.errors.isNotEmpty) {
      _title.text = runtime.store.errors.last.text.split('\n').first.trim();
    }
    if (pendingNote != null && pendingNote.trim().isNotEmpty) {
      _note.text = pendingNote.trim();
    }
    _includeScreenshot = runtime.config.allowScreenshot;
    if (_includeScreenshot) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_capture());
      });
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _capture() async {
    final runtime = context.runtime;
    if (!runtime.config.allowScreenshot) {
      setState(() {
        _basePng = null;
        _includeScreenshot = false;
      });
      return;
    }
    setState(() {
      _capturing = true;
      _error = null;
    });
    final dataUrl = await runtime.takeScreenshot();
    if (!mounted) return;
    Uint8List? decoded;
    if (dataUrl != null && dataUrl.startsWith('data:image/')) {
      final idx = dataUrl.indexOf(',');
      if (idx >= 0) {
        try {
          decoded = base64Decode(dataUrl.substring(idx + 1));
        } catch (_) {}
      }
    }
    setState(() {
      _basePng = decoded;
      _annotations.clear();
      _capturing = false;
    });
  }

  Offset _clampNorm(Offset pos, Size size) => Offset(
        (pos.dx / size.width).clamp(0.0, 1.0),
        (pos.dy / size.height).clamp(0.0, 1.0),
      );

  void _onPanStart(DragStartDetails d, Size size) {
    final p = _clampNorm(d.localPosition, size);
    setState(() {
      if (_tool == ScreenshotTool.pen) {
        _activeStroke = [p];
      } else {
        _dragStart = p;
        _dragCurrent = p;
      }
    });
  }

  void _onPanUpdate(DragUpdateDetails d, Size size) {
    final p = _clampNorm(d.localPosition, size);
    setState(() {
      if (_tool == ScreenshotTool.pen) {
        _activeStroke?.add(p);
      } else {
        _dragCurrent = p;
      }
    });
  }

  void _onPanEnd(DragEndDetails _) {
    setState(() {
      if (_tool == ScreenshotTool.pen && _activeStroke != null && _activeStroke!.isNotEmpty) {
        _annotations.add(ScreenshotAnnotation.pen(List<Offset>.from(_activeStroke!)));
      } else if (_dragStart != null && _dragCurrent != null) {
        final rect = Rect.fromPoints(_dragStart!, _dragCurrent!);
        if (rect.width > 0.01 && rect.height > 0.01) {
          _annotations.add(ScreenshotAnnotation.rect(_tool, rect));
        }
      }
      _activeStroke = null;
      _dragStart = null;
      _dragCurrent = null;
    });
  }

  String _severityLabel(LogSpyStrings s, _IssueSeverity sev) => switch (sev) {
        _IssueSeverity.low => s.severityLow,
        _IssueSeverity.medium => s.severityMedium,
        _IssueSeverity.high => s.severityHigh,
        _IssueSeverity.critical => s.severityCritical,
      };

  Future<void> _submit() async {
    final s = context.ls;
    final uiCtrl = context.ui;
    final runtime = context.runtime;
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = s.reportIssueTitleRequired);
      return;
    }
    if (!runtime.endpoints.hasServer) {
      setState(() => _error = s.reportIssueNoServer);
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    String? shotDataUrl;
    if (_includeScreenshot && _basePng != null) {
      try {
        final bytes = await composeAnnotatedPng(_basePng!, _annotations);
        shotDataUrl = 'data:image/png;base64,${base64Encode(bytes)}';
      } catch (_) {
        shotDataUrl = 'data:image/png;base64,${base64Encode(_basePng!)}';
      }
    }
    final result = await runtime.reportIssue(
      title: title,
      note: _note.text.trim(),
      severity: _severity.name,
      screenshotDataUrl: shotDataUrl,
      includeScreenshot: false,
    );
    if (!mounted) return;
    if (result.ok) {
      final msg = result.issueId != null && result.issueId!.isNotEmpty
          ? uiCtrl.fill(s.reportIssueSentWithId, {'id': result.issueId!.substring(0, math.min(8, result.issueId!.length))})
          : s.reportIssueSent;
      uiCtrl
        ..toast(msg)
        ..closeSheet();
      return;
    }
    setState(() {
      _sending = false;
      _error = uiCtrl.fill(s.reportIssueFailed, {'error': result.error ?? ''});
    });
  }

  Widget _toolButton(
    LogSpyTheme t, {
    required Key key,
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onPressed,
  }) =>
      Material(
        color: selected ? t.accent : t.muted,
        borderRadius: BorderRadius.circular(corner(t, 8)),
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(corner(t, 8)),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: selected ? t.accentForeground : t.foreground),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: selected ? t.accentForeground : t.foreground,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _buildPreview(BuildContext context, LogSpyTheme t, LogSpyStrings s) {
    final png = _basePng;
    final preview = [..._annotations];
    if (_activeStroke != null && _activeStroke!.isNotEmpty) {
      preview.add(ScreenshotAnnotation.pen(_activeStroke!));
    } else if (_dragStart != null && _dragCurrent != null) {
      preview.add(ScreenshotAnnotation.rect(_tool, Rect.fromPoints(_dragStart!, _dragCurrent!)));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _toolButton(
              t,
              key: const ValueKey('logspy-annotate-pen'),
              icon: Icons.edit_outlined,
              label: s.annotatePen,
              selected: _tool == ScreenshotTool.pen,
              onPressed: () => setState(() => _tool = ScreenshotTool.pen),
            ),
            _toolButton(
              t,
              key: const ValueKey('logspy-annotate-box'),
              icon: Icons.crop_square,
              label: s.annotateBox,
              selected: _tool == ScreenshotTool.box,
              onPressed: () => setState(() => _tool = ScreenshotTool.box),
            ),
            _toolButton(
              t,
              key: const ValueKey('logspy-annotate-mask'),
              icon: Icons.visibility_off_outlined,
              label: s.annotateMask,
              selected: _tool == ScreenshotTool.mask,
              onPressed: () => setState(() => _tool = ScreenshotTool.mask),
            ),
            IconButton(
              key: const ValueKey('logspy-annotate-undo'),
              icon: const Icon(Icons.undo, size: 18),
              tooltip: s.undo,
              onPressed: _annotations.isEmpty
                  ? null
                  : () => setState(_annotations.removeLast),
            ),
            IconButton(
              key: const ValueKey('logspy-annotate-clear'),
              icon: const Icon(Icons.delete_outline, size: 18),
              tooltip: s.annotateClear,
              onPressed: _annotations.isEmpty
                  ? null
                  : () => setState(_annotations.clear),
            ),
            IconButton(
              key: const ValueKey('logspy-annotate-retake'),
              icon: const Icon(Icons.camera_alt_outlined, size: 18),
              tooltip: s.annotateRetake,
              onPressed: _capturing ? null : _capture,
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_capturing)
          const SizedBox(
            height: 180,
            child: Center(child: CircularProgressIndicator()),
          )
        else if (png != null)
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(corner(t, 10)),
                child: LayoutBuilder(
                  builder: (context, constraints) => GestureDetector(
                    key: const ValueKey('logspy-annotate-canvas'),
                    onPanStart: (d) => _onPanStart(d, _lastSize(context)),
                    onPanUpdate: (d) => _onPanUpdate(d, _lastSize(context)),
                    onPanEnd: _onPanEnd,
                    child: Stack(
                      fit: StackFit.loose,
                      children: [
                        Image.memory(png, fit: BoxFit.contain, gaplessPlayback: true),
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _AnnotationPainter(preview),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Size _lastSize(BuildContext context) {
    final box = context.findRenderObject();
    if (box is RenderBox && !box.size.isEmpty) return box.size;
    return const Size(1, 1);
  }

  InputDecoration _inputDeco(LogSpyTheme t, String hint) => InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: t.mutedForeground, fontSize: 13.5),
        filled: true,
        fillColor: t.muted,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(corner(t, 10)),
          borderSide: BorderSide.none,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final s = context.ls;
    final uiCtrl = context.ui;
    final allowShot = context.runtime.config.allowScreenshot;
    return LsSheet(
      title: s.reportIssue,
      onClose: uiCtrl.closeSheet,
      onBack: uiCtrl.backToSheet,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!context.runtime.endpoints.hasServer) ...[
            Text(s.reportIssueNoServer, style: TextStyle(color: t.warning, fontSize: 13)),
            const SizedBox(height: 10),
          ],
          Text(s.reportIssueTitle,
              style: TextStyle(color: t.foreground, fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          TextField(
            key: const ValueKey('logspy-issue-title'),
            controller: _title,
            style: TextStyle(color: t.foreground, fontSize: 14),
            decoration: _inputDeco(t, s.reportIssueTitleHint),
          ),
          const SizedBox(height: 10),
          Text(s.reportIssueNote,
              style: TextStyle(color: t.foreground, fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          TextField(
            key: const ValueKey('logspy-issue-note'),
            controller: _note,
            minLines: 2,
            maxLines: 4,
            style: TextStyle(color: t.foreground, fontSize: 14),
            decoration: _inputDeco(t, s.reportIssueNoteHint),
          ),
          const SizedBox(height: 10),
          Text(s.reportIssueSeverity,
              style: TextStyle(color: t.foreground, fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final sev in _IssueSeverity.values)
                _toolButton(
                  t,
                  key: ValueKey('logspy-severity-${sev.name}'),
                  icon: Icons.flag_outlined,
                  label: _severityLabel(s, sev),
                  selected: _severity == sev,
                  onPressed: () => setState(() => _severity = sev),
                ),
            ],
          ),
          const SizedBox(height: 8),
          MergeSemantics(
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.reportIssueIncludeScreenshot,
                  style: TextStyle(color: t.foreground, fontSize: 14)),
              subtitle: allowShot
                  ? null
                  : Text(s.reportIssueScreenshotOff,
                      style: TextStyle(color: t.mutedForeground, fontSize: 12)),
              value: _includeScreenshot && allowShot,
              onChanged: allowShot
                  ? (on) {
                      setState(() => _includeScreenshot = on);
                      if (on && _basePng == null) unawaited(_capture());
                    }
                  : null,
            ),
          ),
          if (_includeScreenshot && allowShot) ...[
            _buildPreview(context, t, s),
            const SizedBox(height: 12),
          ],
          if (_error != null) ...[
            Text(_error!, style: TextStyle(color: t.destructive, fontSize: 13)),
            const SizedBox(height: 8),
          ],
          LsAction(
            key: const ValueKey('logspy-issue-submit'),
            icon: Icons.cloud_upload_outlined,
            label: _sending ? s.reportIssueSending : s.reportIssueSend,
            primary: true,
            onPressed: _sending ? null : () => unawaited(_submit()),
          ),
        ],
      ),
    );
  }
}

class _AnnotationPainter extends CustomPainter {
  _AnnotationPainter(this.annotations);
  final List<ScreenshotAnnotation> annotations;

  @override
  void paint(Canvas canvas, Size size) => _paintAnnotations(canvas, size, annotations);

  @override
  bool shouldRepaint(covariant _AnnotationPainter oldDelegate) => true;
}
