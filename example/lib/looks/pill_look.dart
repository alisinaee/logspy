// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:logspy/logspy.dart';

/// A pill that says "Debug • 3 errors", with the time while recording.
const LogSpyUi pillLook = LogSpyUi(
  button: LogSpyButton(alignment: Alignment(1, 0.8), builder: _pill),
);

// LOGSPY rebuilds the button once a second while it records.
Widget _pill(BuildContext context, LogSpyButtonState state) {
  final errors = state.errorCount;
  final since = state.recordingSince;
  final text = [
    'Debug',
    errors == 1 ? '1 error' : '$errors errors',
    if (since != null) _clock(DateTime.now().difference(since)),
  ].join(' • ');
  return Container(
    constraints: const BoxConstraints(minHeight: 44),
    padding: const EdgeInsets.symmetric(horizontal: 16),
    decoration: BoxDecoration(
      color: since != null ? const Color(0xFFB91C1C) : const Color(0xFF4F46E5),
      borderRadius: BorderRadius.circular(999),
      boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 8, offset: Offset(0, 3))],
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          since != null ? Icons.fiber_manual_record : Icons.bug_report_rounded,
          color: Colors.white,
          size: 16,
        ),
        const SizedBox(width: 8),
        Text(
          text,
          style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );
}

String _clock(Duration d) =>
    '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
