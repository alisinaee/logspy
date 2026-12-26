// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Masks sensitive widgets (card numbers, OTPs, personal data) during LOGSPY
/// screenshot captures.
///
/// Outside a screenshot capture, [child] renders completely unchanged with no
/// layout or visual difference.
class LogSpyMask extends StatelessWidget {
  /// Creates a mask around [child].
  const LogSpyMask({super.key, required this.child});

  /// The sensitive widget to hide while capturing a screenshot.
  final Widget child;

  /// Raised by LOGSPY's overlay right before capturing a screenshot and reset
  /// immediately afterwards.
  static final ValueNotifier<bool> capturing = ValueNotifier<bool>(false);

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: capturing,
      builder: (context, hidden, _) {
        if (!hidden) return child;
        return Stack(
          alignment: Alignment.center,
          children: [
            Visibility(
              visible: false,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: child,
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFF1F2430),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
