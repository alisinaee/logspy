// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:logspy/logspy.dart';

/// A small, faint button: one dot for the connection and the number of errors.
const LogSpyUi minimalLook = LogSpyUi(
  button: LogSpyButton(alignment: Alignment(1, -0.6), idleOpacity: 0.6, builder: _dot),
);

Widget _dot(BuildContext context, LogSpyButtonState state) {
  final color = switch (state.connection) {
    LogSpyConnection.online => const Color(0xFF22C55E),
    LogSpyConnection.connecting => const Color(0xFFF59E0B),
    LogSpyConnection.offline => const Color(0xFFF87171),
    LogSpyConnection.off => const Color(0xFF9AA3B2),
  };
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
    decoration: BoxDecoration(
      color: const Color(0xE6000000),
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: const Color(0x66FFFFFF)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        if (state.errorCount > 0) ...[
          const SizedBox(width: 6),
          Text(
            '${state.errorCount}',
            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ],
      ],
    ),
  );
}
