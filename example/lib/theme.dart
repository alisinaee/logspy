// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:logspy/logspy.dart';

import 'client.dart';
import 'demo_targets.dart';

abstract final class AppPalette {
  static const Color bg = Color(0xFF0B0D12);
  static const Color card = Color(0xFF12151C);
  static const Color raised = Color(0xFF181C25);
  static const Color border = Color(0xFF1F2430);
  static const Color borderStrong = Color(0xFF2B3242);
  static const Color fg = Color(0xFFE7E9EE);
  static const Color muted = Color(0xFF9AA3B2);
  static const Color violet = Color(0xFF8B5CF6);
  static const Color violetSoft = Color(0xFFA78BFA);
  static const Color green = Color(0xFF22C55E);
  static const Color sky = Color(0xFF38BDF8);
  static const Color amber = Color(0xFFF59E0B);
  static const Color red = Color(0xFFF87171);
}

class DemoStatusBar extends StatelessWidget {
  const DemoStatusBar({super.key, required this.isIphone});

  final bool isIphone;

  @override
  Widget build(BuildContext context) {
    // Drawn above the app's Scaffold, so give the text a Material ancestor.
    return Material(type: MaterialType.transparency, child: _bar());
  }

  Widget _bar() {
    return Container(
      height: isIphone ? 50 : 38,
      padding: EdgeInsets.symmetric(horizontal: isIphone ? 24 : 20),
      alignment: Alignment.center,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            '9:41',
            style: TextStyle(
              color: AppPalette.fg,
              fontSize: isIphone ? 14 : 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isIphone) ...[
                const Icon(Icons.signal_cellular_alt_rounded, color: AppPalette.fg, size: 15),
                const SizedBox(width: 5),
              ],
              const Icon(Icons.wifi_rounded, color: AppPalette.fg, size: 15),
              const SizedBox(width: 5),
              const Icon(Icons.battery_full_rounded, color: AppPalette.fg, size: 16),
            ],
          ),
        ],
      ),
    );
  }
}

class AppHeaderRow extends StatelessWidget {
  const AppHeaderRow({super.key, required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: AppPalette.violet,
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(Icons.radar_rounded, color: Colors.white, size: 20),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: AppPalette.fg,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(color: AppPalette.muted, fontSize: 12, height: 1.1),
              ),
            ],
          ),
        ),
        ValueListenableBuilder<LogSpyConnection>(
          valueListenable: LogSpy.connection,
          builder: (context, state, _) {
            final (label, color) = switch ((LogSpy.isEnabled, state)) {
              (false, _) || (true, LogSpyConnection.off) => ('Off', AppPalette.muted),
              (true, LogSpyConnection.online) => ('Online', AppPalette.green),
              (true, LogSpyConnection.connecting) => ('Connecting', AppPalette.amber),
              (true, LogSpyConnection.offline) => ('Offline', AppPalette.red),
            };
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppPalette.card,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: AppPalette.borderStrong),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: const TextStyle(
                      color: AppPalette.fg,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          color: AppPalette.muted,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.9,
        ),
      ),
    );
  }
}

class TagChip extends StatelessWidget {
  const TagChip(this.label, {super.key, this.color});

  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color != null ? color!.withValues(alpha: 0.14) : AppPalette.raised,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: color != null ? color!.withValues(alpha: 0.35) : AppPalette.border,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color ?? AppPalette.muted,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class TapBadge extends StatelessWidget {
  const TapBadge({super.key, required this.text, required this.tint});

  final String text;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tint.withValues(alpha: 0.35)),
      ),
      child: Text(text, style: TextStyle(color: tint, fontSize: 11, fontWeight: FontWeight.w700)),
    );
  }
}

String deviceSubtitle(String fallback) {
  return switch (demoDevice()) {
    'iphone' => '$fallback · iPhone demo',
    'android' => '$fallback · Android demo',
    'pwa' => '$fallback · PWA demo',
    _ => fallback,
  };
}

String? roomShortId() {
  final raw = LogSpy.debugLink;
  if (raw == null) return null;
  // The panel routes by hash, so the query is inside the fragment.
  final address = Uri.tryParse(Uri.tryParse(raw)?.fragment ?? '')?.queryParameters['address'];
  if (address == null || address.isEmpty) return null;
  return address.length <= 4 ? address : address.substring(0, 4);
}

Future<void> showStyledDialog(
  BuildContext context, {
  required String title,
  required String message,
  IconData icon = Icons.chat_outlined,
  Color iconColor = AppPalette.violetSoft,
}) {
  return showDialog<void>(
    context: context,
    builder:
        (dialogContext) => AlertDialog(
          backgroundColor: AppPalette.raised,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: AppPalette.borderStrong),
          ),
          title: Row(
            children: [
              Icon(icon, color: iconColor, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          content: Text(message, style: const TextStyle(color: AppPalette.muted, fontSize: 14)),
          actions: [
            TextButton(
              key: DemoTargets.key('dialog.close'),
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close', style: TextStyle(color: AppPalette.violetSoft)),
            ),
          ],
        ),
  );
}

Future<void> showStyledSheet(
  BuildContext context, {
  required String title,
  required String message,
  IconData icon = Icons.vertical_align_bottom_rounded,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppPalette.card,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      side: BorderSide(color: AppPalette.borderStrong),
    ),
    builder:
        (sheetContext) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppPalette.violet.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppPalette.violet.withValues(alpha: 0.35)),
                ),
                child: Icon(icon, color: AppPalette.violetSoft),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppPalette.fg,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: AppPalette.muted),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppPalette.violet,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  child: const Text('Done'),
                ),
              ),
            ],
          ),
        ),
  );
}
