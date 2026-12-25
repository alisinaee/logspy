import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:logspy/logspy.dart';

import '../client.dart';
import '../looks/looks_page.dart';
import '../theme.dart';

class _LabAction {
  const _LabAction({
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.tint,
    required this.run,
    this.doneBadge,
  });

  final String label;
  final String subtitle;
  final IconData icon;
  final Color tint;
  final FutureOr<void> Function() run;
  final String? doneBadge;
}

class LabTab extends StatefulWidget {
  const LabTab({super.key});

  @override
  State<LabTab> createState() => _LabTabState();
}

class _LabTabState extends State<LabTab> {
  final Map<String, int> _tapCounts = <String, int>{};
  final Set<String> _busy = <String>{};
  final Map<String, String> _badges = <String, String>{};

  int get _totalSent => _tapCounts.values.fold(0, (a, b) => a + b);

  void _trigger(_LabAction action) {
    setState(() {
      _tapCounts[action.label] = (_tapCounts[action.label] ?? 0) + 1;
    });
    final result = action.run();
    if (result is Future<void>) {
      setState(() => _busy.add(action.label));
      unawaited(
        result.whenComplete(() {
          if (!mounted) return;
          setState(() {
            _busy.remove(action.label);
            if (action.doneBadge != null) {
              _badges[action.label] = action.doneBadge!;
            }
          });
        }),
      );
    } else if (action.doneBadge != null) {
      setState(() => _badges[action.label] = action.doneBadge!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final consoleActions = <_LabAction>[
      _LabAction(
        label: 'print and debugPrint',
        subtitle: 'Captures print() & Flutter debugPrint',
        icon: Icons.terminal_rounded,
        tint: AppPalette.violetSoft,
        run: () {
          // ignore: avoid_print
          print('Plain print line');
          debugPrint('debugPrint line');
        },
      ),
      _LabAction(
        label: 'LogSpy.log with data',
        subtitle: 'Structured info log with expandable JSON',
        icon: Icons.data_object_rounded,
        tint: AppPalette.sky,
        run: () {
          LogSpy.log(
            'Cart updated',
            level: LogSpyLevel.info,
            data: const <String, Object?>{
              'items': <Map<String, Object?>>[
                <String, Object?>{'sku': 'A-1', 'qty': 2},
                <String, Object?>{'sku': 'B-7', 'qty': 1},
              ],
              'total': 129000,
            },
          );
        },
      ),
      _LabAction(
        label: 'Talker logs',
        subtitle: 'Info, warning & handled error via adapter',
        icon: Icons.chat_bubble_outline_rounded,
        tint: AppPalette.violetSoft,
        run: () {
          talker.info('Talker info');
          talker.warning('Talker warning');
          talker.handle(StateError('Handled by Talker'), StackTrace.current);
        },
      ),
    ];

    final networkActions = <_LabAction>[
      _LabAction(
        label: 'Dio GET and 404',
        subtitle: '200 OK & 404 via LogSpyDioInterceptor',
        icon: Icons.cloud_download_outlined,
        tint: AppPalette.green,
        doneBadge: '200 · 404',
        run: () async {
          await dio.get<Object?>('/todos/1');
          try {
            await dio.get<Object?>('/does-not-exist');
          } on Exception catch (_) {
            talker.warning('Dio said 404');
          }
        },
      ),
      _LabAction(
        label: 'http POST',
        subtitle: '201 Created with Authorization redacted',
        icon: Icons.cloud_upload_outlined,
        tint: AppPalette.sky,
        doneBadge: '201',
        run: () async {
          await client.post(
            Uri.parse('https://jsonplaceholder.typicode.com/posts'),
            headers: const <String, String>{
              'content-type': 'application/json',
              'authorization': 'Bearer secret',
            },
            body: '{"title":"hello","body":"from LOGSPY","userId":1}',
          );
        },
      ),
      _LabAction(
        label: 'Payment service down',
        subtitle: 'A request that gets no answer',
        icon: Icons.cloud_off_outlined,
        tint: AppPalette.red,
        doneBadge: 'no answer',
        run: () async {
          try {
            // `.invalid` never resolves, so no server is ever reached.
            await dio.post<Object?>('https://payments.example.invalid/v1/charges');
          } on Exception catch (_) {
            talker.warning('Payment service gave no answer');
          }
        },
      ),
    ];

    final errorActions = <_LabAction>[
      _LabAction(
        label: 'Flutter error',
        subtitle: 'FlutterErrorDetails with full stack trace',
        icon: Icons.error_outline_rounded,
        tint: AppPalette.red,
        run: () {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: Exception('A widget failed (example)'),
              stack: StackTrace.current,
              library: 'example',
            ),
          );
        },
      ),
      _LabAction(
        label: 'Uncaught async error',
        subtitle: 'Uncaught zone error, also sent to Sentry',
        icon: Icons.bug_report_outlined,
        tint: AppPalette.amber,
        run: () {
          Future<void>.delayed(Duration.zero, () => throw StateError('Uncaught (example)'));
        },
      ),
    ];

    final navActions = <_LabAction>[
      _LabAction(
        label: 'Open page',
        subtitle: 'Push /details onto the Routes timeline',
        icon: Icons.open_in_new_rounded,
        tint: AppPalette.violetSoft,
        run: () => Navigator.of(context).pushNamed('/details'),
      ),
      _LabAction(
        label: 'Open dialog',
        subtitle: 'Track a modal dialog route',
        icon: Icons.chat_outlined,
        tint: AppPalette.violetSoft,
        run:
            () =>
                showStyledDialog(context, title: 'A dialog', message: 'Logged as a dialog route.'),
      ),
      _LabAction(
        label: 'Open sheet',
        subtitle: 'Track a modal bottom sheet route',
        icon: Icons.vertical_align_bottom_rounded,
        tint: AppPalette.violetSoft,
        run:
            () => showStyledSheet(
              context,
              title: 'A bottom sheet',
              message: 'Logged as a modal sheet route.',
            ),
      ),
    ];

    final looksAction = _LabAction(
      label: 'Customize LOGSPY',
      subtitle: 'Themes, buttons, tabs and languages',
      icon: Icons.palette_outlined,
      tint: AppPalette.violetSoft,
      run: () => Navigator.of(context).pushNamed(LooksPage.route),
    );

    final viewerAction = _LabAction(
      label: 'Open LOGSPY viewer',
      subtitle: 'Inspect logs, network & errors on-device',
      icon: Icons.visibility_outlined,
      tint: Colors.white,
      run: LogSpy.openViewer,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 92),
      children: [
        AppHeaderRow(title: 'LOGSPY Lab', subtitle: deviceSubtitle('Raw SDK triggers')),
        const SizedBox(height: 14),
        _SessionBanner(totalSent: _totalSent),
        const SizedBox(height: 18),
        const SectionLabel('Console & logs'),
        const SizedBox(height: 8),
        _ActionGroup(
          actions: consoleActions,
          tapCounts: _tapCounts,
          busy: _busy,
          badges: _badges,
          onTap: _trigger,
        ),
        const SizedBox(height: 16),
        const SectionLabel('Network'),
        const SizedBox(height: 8),
        _ActionGroup(
          actions: networkActions,
          tapCounts: _tapCounts,
          busy: _busy,
          badges: _badges,
          onTap: _trigger,
        ),
        const SizedBox(height: 16),
        const SectionLabel('Errors'),
        const SizedBox(height: 8),
        _ActionGroup(
          actions: errorActions,
          tapCounts: _tapCounts,
          busy: _busy,
          badges: _badges,
          onTap: _trigger,
        ),
        const SizedBox(height: 16),
        const SectionLabel('Navigation'),
        const SizedBox(height: 8),
        _ActionGroup(
          actions: navActions,
          tapCounts: _tapCounts,
          busy: _busy,
          badges: _badges,
          onTap: _trigger,
        ),
        const SizedBox(height: 16),
        const SectionLabel('On-device viewer'),
        const SizedBox(height: 8),
        _ViewerCard(
          action: viewerAction,
          taps: _tapCounts[viewerAction.label] ?? 0,
          onTap: () => _trigger(viewerAction),
        ),
        const SizedBox(height: 8),
        _ViewerCard(
          action: looksAction,
          taps: _tapCounts[looksAction.label] ?? 0,
          onTap: () => _trigger(looksAction),
        ),
        const SizedBox(height: 16),
        const _NetworkImageCard(),
      ],
    );
  }
}

class _SessionBanner extends StatelessWidget {
  const _SessionBanner({required this.totalSent});

  final int totalSent;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<LogSpyConnection>(
      valueListenable: LogSpy.connection,
      builder: (context, state, _) {
        final id = roomShortId();
        final heading = switch ((LogSpy.isEnabled, id)) {
          (false, _) => 'LOGSPY is off',
          (true, final shortId?) => 'Room $shortId',
          (true, null) => 'LOGSPY: ${state.name}',
        };
        final caption =
            LogSpy.isEnabled
                ? 'Tap an action below to fire an isolated SDK event.'
                : 'Run with LOGSPY_ENABLED=true and LOGSPY_SERVER';
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppPalette.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppPalette.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      heading,
                      style: const TextStyle(
                        color: AppPalette.fg,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TapBadge(
                    text: '$totalSent sent',
                    tint: totalSent > 0 ? AppPalette.violetSoft : AppPalette.muted,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(caption, style: const TextStyle(color: AppPalette.muted, fontSize: 12)),
            ],
          ),
        );
      },
    );
  }
}

class _ActionGroup extends StatelessWidget {
  const _ActionGroup({
    required this.actions,
    required this.tapCounts,
    required this.busy,
    required this.badges,
    required this.onTap,
  });

  final List<_LabAction> actions;
  final Map<String, int> tapCounts;
  final Set<String> busy;
  final Map<String, String> badges;
  final void Function(_LabAction action) onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppPalette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppPalette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const Divider(height: 1, thickness: 1, color: AppPalette.border),
            _ActionRow(
              action: actions[i],
              taps: tapCounts[actions[i].label] ?? 0,
              isBusy: busy.contains(actions[i].label),
              badge: badges[actions[i].label],
              onTap: () => onTap(actions[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.action,
    required this.taps,
    required this.isBusy,
    required this.badge,
    required this.onTap,
  });

  final _LabAction action;
  final int taps;
  final bool isBusy;
  final String? badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashColor: AppPalette.violet.withValues(alpha: 0.14),
        highlightColor: AppPalette.raised,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: action.tint.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: action.tint.withValues(alpha: 0.28)),
                ),
                child: Icon(action.icon, color: action.tint, size: 18),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      action.label,
                      style: const TextStyle(
                        color: AppPalette.fg,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      action.subtitle,
                      style: const TextStyle(color: AppPalette.muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isBusy)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: AppPalette.violetSoft),
                )
              else if (badge != null || taps > 0)
                TapBadge(text: badge ?? '×$taps', tint: action.tint)
              else
                const Icon(Icons.chevron_right_rounded, color: AppPalette.muted, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

class _ViewerCard extends StatelessWidget {
  const _ViewerCard({required this.action, required this.taps, required this.onTap});

  final _LabAction action;
  final int taps;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppPalette.violet.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppPalette.violet.withValues(alpha: 0.38)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          splashColor: AppPalette.violet.withValues(alpha: 0.18),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppPalette.violet,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(action.icon, color: Colors.white, size: 18),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        action.label,
                        style: const TextStyle(
                          color: AppPalette.fg,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        action.subtitle,
                        style: const TextStyle(color: AppPalette.muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (taps > 0)
                  TapBadge(text: '×$taps', tint: AppPalette.violetSoft)
                else
                  const Icon(Icons.arrow_forward_rounded, color: AppPalette.violetSoft, size: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NetworkImageCard extends StatelessWidget {
  const _NetworkImageCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppPalette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppPalette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Expanded(
                child: Text(
                  'Image.network sample',
                  style: TextStyle(color: AppPalette.fg, fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              TagChip('Network → Img'),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            ),
            clipBehavior: Clip.antiAlias,
            child: Image.network(
              'https://picsum.photos/seed/logspy/400/160',
              height: 136,
              width: double.infinity,
              fit: BoxFit.cover,
              // Static placeholder keeps pumpAndSettle deterministic in tests.
              loadingBuilder: (context, child, progress) {
                if (progress == null) return child;
                return const SizedBox(
                  height: 136,
                  child: ColoredBox(
                    color: AppPalette.raised,
                    child: Center(
                      child: Icon(Icons.image_outlined, color: AppPalette.muted, size: 24),
                    ),
                  ),
                );
              },
              errorBuilder:
                  (context, error, stack) => const SizedBox(
                    height: 136,
                    child: ColoredBox(
                      color: AppPalette.raised,
                      child: Center(
                        child: Text(
                          'Image request logged',
                          style: TextStyle(color: AppPalette.muted, fontSize: 12),
                        ),
                      ),
                    ),
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
