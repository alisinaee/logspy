// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:logspy/logspy.dart';

/// Your own accent colour, corners, logo and name.
final LogSpyUi brandLook = LogSpyUi(
  theme: LogSpyTheme.dark(accent: const Color(0xFF0F766E)).copyWith(radius: 8),
  title: 'Acme QA',
  logo: const AcmeLogo(),
  button: const LogSpyButton(icon: Icon(Icons.bolt_rounded, size: 24)),
);

class AcmeLogo extends StatelessWidget {
  const AcmeLogo({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: const Color(0xFF0F766E),
        borderRadius: BorderRadius.circular(6),
      ),
      child: const Icon(Icons.bolt_rounded, color: Colors.white, size: 18),
    );
  }
}
