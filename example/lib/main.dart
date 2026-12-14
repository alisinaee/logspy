// LOGSPY example: every capture path, next to Sentry, Talker and Dio.
//
// Run with a LOGSPY server on your network:
//   flutter run --dart-define=LOGSPY_ENABLED=true --dart-define=LOGSPY_SERVER=192.168.1.20:6752
//
// Without the flags LOGSPY stays off and the app runs as normal.
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:logspy/logspy.dart';
import 'package:logspy_dio/logspy_dio.dart';
import 'package:logspy_talker/logspy_talker.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:talker/talker.dart';
import 'package:talker_dio_logger/talker_dio_logger.dart';

final talker = Talker();

final dio = Dio(BaseOptions(baseUrl: 'https://jsonplaceholder.typicode.com'))
  ..interceptors.addAll([
    TalkerDioLogger(talker: talker),
    // Add LOGSPY last so it sees what the other interceptors did.
    LogSpyDioInterceptor(),
  ]);

final client = LogSpyHttpClient(http.Client());

/// Which web demo shell is hosting the app (`iphone`, `android`, `pwa`), or null.
String? demoDevice() {
  if (!kIsWeb) return null;
  final device = Uri.base.queryParameters['device'];
  return switch (device) {
    'iphone' || 'android' || 'pwa' => device,
    _ => null,
  };
}

/// The web demo opens the app as `?device=iphone`, `android` or `pwa`; each
/// shows up in the panel under its own title. Elsewhere the dart-defines rule.
LogSpyConfig? demoConfig() {
  final title = switch (demoDevice()) {
    'iphone' => 'iPhone demo',
    'android' => 'Android demo',
    'pwa' => 'PWA demo',
    _ => null,
  };
  return title == null ? null : LogSpyConfig.fromEnvironment().copyWith(title: title);
}

// LogSpy.run goes outermost. Sentry, Crashlytics and your own zone go inside.
void main() => LogSpy.run(
  () async {
    LogSpyTalker.attach(talker);
    await SentryFlutter.init(
      (options) => options.dsn = const String.fromEnvironment('SENTRY_DSN'),
      appRunner: () => runApp(const ExampleApp()),
    );
  },
  config: demoConfig(),
  // Flutter web has no PlatformDispatcher.onError: hand uncaught async errors
  // to Sentry here. Native platforms need nothing.
  onError: kIsWeb ? (error, stack) => Sentry.captureException(error, stackTrace: stack) : null,
);

abstract final class _Palette {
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

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    final base = ThemeData.dark(useMaterial3: true);
    return MaterialApp(
      title: 'LOGSPY example',
      debugShowCheckedModeBanner: false,
      theme: base.copyWith(
        scaffoldBackgroundColor: _Palette.bg,
        colorScheme: const ColorScheme.dark(
          primary: _Palette.violet,
          onPrimary: Colors.white,
          secondary: _Palette.violetSoft,
          surface: _Palette.card,
          onSurface: _Palette.fg,
          error: _Palette.red,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: _Palette.bg,
          foregroundColor: _Palette.fg,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
        dividerColor: _Palette.border,
      ),
      // Adds the floating button and on-device viewer.
      builder: LogSpy.overlay,
      navigatorObservers: [LogSpy.navigatorObserver, SentryNavigatorObserver()],
      routes: {'/': (_) => const HomePage(), '/details': (_) => const DetailsPage()},
    );
  }
}

class _DemoAction {
  const _DemoAction({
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

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final Map<String, int> _tapCounts = <String, int>{};
  final Set<String> _busy = <String>{};
  final Map<String, String> _badges = <String, String>{};

  int get _totalSent => _tapCounts.values.fold(0, (a, b) => a + b);

  void _trigger(_DemoAction action) {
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

  String _subtitleLabel() {
    return switch (demoDevice()) {
      'iphone' => 'iPhone demo',
      'android' => 'Android demo',
      'pwa' => 'PWA demo',
      _ => 'SDK example',
    };
  }

  @override
  Widget build(BuildContext context) {
    final consoleActions = <_DemoAction>[
      _DemoAction(
        label: 'print and debugPrint',
        subtitle: 'Captures print() & Flutter debugPrint',
        icon: Icons.terminal_rounded,
        tint: _Palette.violetSoft,
        run: () {
          // ignore: avoid_print
          print('Plain print line');
          debugPrint('debugPrint line');
        },
      ),
      _DemoAction(
        label: 'LogSpy.log with data',
        subtitle: 'Structured info log with expandable JSON',
        icon: Icons.data_object_rounded,
        tint: _Palette.sky,
        run: () {
          LogSpy.log(
            'Cart updated',
            level: LogSpyLevel.info,
            data: {
              'items': [
                {'sku': 'A-1', 'qty': 2},
                {'sku': 'B-7', 'qty': 1},
              ],
              'total': 129000,
            },
          );
        },
      ),
      _DemoAction(
        label: 'Talker logs',
        subtitle: 'Info, warning & handled error via adapter',
        icon: Icons.chat_bubble_outline_rounded,
        tint: _Palette.violetSoft,
        run: () {
          talker.info('Talker info');
          talker.warning('Talker warning');
          talker.handle(StateError('Handled by Talker'), StackTrace.current);
        },
      ),
    ];

    final networkActions = <_DemoAction>[
      _DemoAction(
        label: 'Dio GET and 404',
        subtitle: '200 OK & 404 via LogSpyDioInterceptor',
        icon: Icons.cloud_download_outlined,
        tint: _Palette.green,
        doneBadge: '200 · 404',
        run: () async {
          await dio.get<Object?>('/todos/1');
          try {
            await dio.get<Object?>('/does-not-exist');
          } on DioException catch (error) {
            talker.warning('Dio said ${error.response?.statusCode}');
          }
        },
      ),
      _DemoAction(
        label: 'http POST',
        subtitle: '201 Created with Authorization redacted',
        icon: Icons.cloud_upload_outlined,
        tint: _Palette.sky,
        doneBadge: '201',
        run: () async {
          await client.post(
            Uri.parse('https://jsonplaceholder.typicode.com/posts'),
            headers: {'content-type': 'application/json', 'authorization': 'Bearer secret'},
            body: '{"title":"hello","body":"from LOGSPY","userId":1}',
          );
        },
      ),
    ];

    final errorActions = <_DemoAction>[
      _DemoAction(
        label: 'Flutter error',
        subtitle: 'FlutterErrorDetails with full stack trace',
        icon: Icons.error_outline_rounded,
        tint: _Palette.red,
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
      _DemoAction(
        label: 'Uncaught async error',
        subtitle: 'Uncaught zone error, also sent to Sentry',
        icon: Icons.bug_report_outlined,
        tint: _Palette.amber,
        run: () {
          Future<void>.delayed(Duration.zero, () => throw StateError('Uncaught (example)'));
        },
      ),
    ];

    final navActions = <_DemoAction>[
      _DemoAction(
        label: 'Open page',
        subtitle: 'Push /details onto the Routes timeline',
        icon: Icons.open_in_new_rounded,
        tint: _Palette.violetSoft,
        run: () => Navigator.of(context).pushNamed('/details'),
      ),
      _DemoAction(
        label: 'Open dialog',
        subtitle: 'Track a modal dialog route',
        icon: Icons.chat_outlined,
        tint: _Palette.violetSoft,
        run: () => _showStyledDialog(context),
      ),
      _DemoAction(
        label: 'Open sheet',
        subtitle: 'Track a modal bottom sheet route',
        icon: Icons.vertical_align_bottom_rounded,
        tint: _Palette.violetSoft,
        run: () => _showStyledSheet(context),
      ),
    ];

    final viewerAction = _DemoAction(
      label: 'Open LOGSPY viewer',
      subtitle: 'Inspect logs, network & errors on-device',
      icon: Icons.visibility_outlined,
      tint: Colors.white,
      run: LogSpy.openViewer,
    );

    final device = demoDevice();
    final content = Column(
      children: [
        if (device == 'iphone' || device == 'android') _DemoStatusBar(isIphone: device == 'iphone'),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 92),
            children: [
              _HeaderRow(subtitle: _subtitleLabel()),
              const SizedBox(height: 14),
              _SessionCard(totalSent: _totalSent),
              const SizedBox(height: 18),
              const _SectionLabel('Console & logs'),
              const SizedBox(height: 8),
              _ActionGroup(
                actions: consoleActions,
                tapCounts: _tapCounts,
                busy: _busy,
                badges: _badges,
                onTap: _trigger,
              ),
              const SizedBox(height: 16),
              const _SectionLabel('Network'),
              const SizedBox(height: 8),
              _ActionGroup(
                actions: networkActions,
                tapCounts: _tapCounts,
                busy: _busy,
                badges: _badges,
                onTap: _trigger,
              ),
              const SizedBox(height: 16),
              const _SectionLabel('Errors'),
              const SizedBox(height: 8),
              _ActionGroup(
                actions: errorActions,
                tapCounts: _tapCounts,
                busy: _busy,
                badges: _badges,
                onTap: _trigger,
              ),
              const SizedBox(height: 16),
              const _SectionLabel('Navigation'),
              const SizedBox(height: 8),
              _ActionGroup(
                actions: navActions,
                tapCounts: _tapCounts,
                busy: _busy,
                badges: _badges,
                onTap: _trigger,
              ),
              const SizedBox(height: 16),
              const _SectionLabel('On-device viewer'),
              const SizedBox(height: 8),
              _ViewerCard(
                action: viewerAction,
                taps: _tapCounts[viewerAction.label] ?? 0,
                onTap: () => _trigger(viewerAction),
              ),
              const SizedBox(height: 16),
              const _NetworkImageCard(),
            ],
          ),
        ),
      ],
    );

    return Scaffold(
      body:
          device == 'iphone' || device == 'android'
              ? content
              : SafeArea(bottom: false, child: content),
    );
  }

  Future<void> _showStyledDialog(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            backgroundColor: _Palette.raised,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: const BorderSide(color: _Palette.borderStrong),
            ),
            title: const Row(
              children: [
                Icon(Icons.chat_outlined, color: _Palette.violetSoft, size: 20),
                SizedBox(width: 10),
                Text('A dialog', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ],
            ),
            content: const Text(
              'Logged as a dialog route.',
              style: TextStyle(color: _Palette.muted, fontSize: 14),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Close', style: TextStyle(color: _Palette.violetSoft)),
              ),
            ],
          ),
    );
  }

  Future<void> _showStyledSheet(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: _Palette.card,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: _Palette.borderStrong),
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
                    color: _Palette.violet.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _Palette.violet.withValues(alpha: 0.35)),
                  ),
                  child: const Icon(
                    Icons.vertical_align_bottom_rounded,
                    color: _Palette.violetSoft,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'A bottom sheet',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: _Palette.fg),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Logged as a modal sheet route.',
                  style: TextStyle(fontSize: 13, color: _Palette.muted),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: _Palette.violet,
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
}

class _DemoStatusBar extends StatelessWidget {
  const _DemoStatusBar({required this.isIphone});

  final bool isIphone;

  @override
  Widget build(BuildContext context) {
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
              color: _Palette.fg,
              fontSize: isIphone ? 14 : 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isIphone) ...[
                const Icon(Icons.signal_cellular_alt_rounded, color: _Palette.fg, size: 15),
                const SizedBox(width: 5),
              ],
              const Icon(Icons.wifi_rounded, color: _Palette.fg, size: 15),
              const SizedBox(width: 5),
              const Icon(Icons.battery_full_rounded, color: _Palette.fg, size: 16),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({required this.subtitle});

  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: _Palette.violet,
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(Icons.radar_rounded, color: Colors.white, size: 20),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'LOGSPY',
                style: TextStyle(
                  color: _Palette.fg,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(color: _Palette.muted, fontSize: 12, height: 1.1),
              ),
            ],
          ),
        ),
        ValueListenableBuilder<LogSpyConnection>(
          valueListenable: LogSpy.connection,
          builder: (context, state, _) {
            final (label, color) = switch ((LogSpy.isEnabled, state)) {
              (false, _) || (true, LogSpyConnection.off) => ('Off', _Palette.muted),
              (true, LogSpyConnection.online) => ('Online', _Palette.green),
              (true, LogSpyConnection.connecting) => ('Connecting', _Palette.amber),
              (true, LogSpyConnection.offline) => ('Offline', _Palette.red),
            };
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: _Palette.card,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: _Palette.borderStrong),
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
                      color: _Palette.fg,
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

class _SessionCard extends StatelessWidget {
  const _SessionCard({required this.totalSent});

  final int totalSent;

  String? _roomShortId() {
    final raw = LogSpy.debugLink;
    if (raw == null) return null;
    final address = Uri.tryParse(raw)?.queryParameters['address'];
    if (address == null || address.isEmpty) return null;
    return address.length <= 4 ? address : address.substring(0, 4);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<LogSpyConnection>(
      valueListenable: LogSpy.connection,
      builder: (context, state, _) {
        final roomId = _roomShortId();
        final heading = switch ((LogSpy.isEnabled, roomId)) {
          (false, _) => 'LOGSPY is off',
          (true, final id?) => 'Room $id',
          (true, null) => 'LOGSPY: ${state.name}',
        };
        final caption =
            LogSpy.isEnabled
                ? 'Tap an action below to stream it to the panel.'
                : 'Run with LOGSPY_ENABLED=true and LOGSPY_SERVER';
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _Palette.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _Palette.border),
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
                        color: _Palette.fg,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color:
                          totalSent > 0 ? _Palette.violet.withValues(alpha: 0.16) : _Palette.raised,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color:
                            totalSent > 0
                                ? _Palette.violet.withValues(alpha: 0.35)
                                : _Palette.border,
                      ),
                    ),
                    child: Text(
                      '$totalSent sent',
                      style: TextStyle(
                        color: totalSent > 0 ? _Palette.violetSoft : _Palette.muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(caption, style: const TextStyle(color: _Palette.muted, fontSize: 12)),
              const SizedBox(height: 10),
              const Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _TagChip('Dio'),
                  _TagChip('Talker'),
                  _TagChip('Sentry'),
                  _TagChip('http'),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: _Palette.raised,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _Palette.border),
      ),
      child: Text(
        label,
        style: const TextStyle(color: _Palette.muted, fontSize: 11, fontWeight: FontWeight.w500),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          color: _Palette.muted,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.9,
        ),
      ),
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

  final List<_DemoAction> actions;
  final Map<String, int> tapCounts;
  final Set<String> busy;
  final Map<String, String> badges;
  final void Function(_DemoAction action) onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: _Palette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _Palette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const Divider(height: 1, thickness: 1, color: _Palette.border),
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

  final _DemoAction action;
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
        splashColor: _Palette.violet.withValues(alpha: 0.14),
        highlightColor: _Palette.raised,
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
                        color: _Palette.fg,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      action.subtitle,
                      style: const TextStyle(color: _Palette.muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isBusy)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: _Palette.violetSoft),
                )
              else if (badge != null || taps > 0)
                _TapBadge(text: badge ?? '×$taps', tint: action.tint)
              else
                const Icon(Icons.chevron_right_rounded, color: _Palette.muted, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

class _TapBadge extends StatelessWidget {
  const _TapBadge({required this.text, required this.tint});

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

class _ViewerCard extends StatelessWidget {
  const _ViewerCard({required this.action, required this.taps, required this.onTap});

  final _DemoAction action;
  final int taps;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: _Palette.violet.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _Palette.violet.withValues(alpha: 0.38)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          splashColor: _Palette.violet.withValues(alpha: 0.18),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: _Palette.violet,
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
                          color: _Palette.fg,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        action.subtitle,
                        style: const TextStyle(color: _Palette.muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (taps > 0)
                  _TapBadge(text: '×$taps', tint: _Palette.violetSoft)
                else
                  const Icon(Icons.arrow_forward_rounded, color: _Palette.violetSoft, size: 18),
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
        color: _Palette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _Palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Expanded(
                child: Text(
                  'Image.network sample',
                  style: TextStyle(color: _Palette.fg, fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              _TagChip('Network → Img'),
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
                    color: _Palette.raised,
                    child: Center(
                      child: Icon(Icons.image_outlined, color: _Palette.muted, size: 24),
                    ),
                  ),
                );
              },
              errorBuilder:
                  (context, error, stack) => const SizedBox(
                    height: 136,
                    child: ColoredBox(
                      color: _Palette.raised,
                      child: Center(
                        child: Text(
                          'Image request logged',
                          style: TextStyle(color: _Palette.muted, fontSize: 12),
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

class DetailsPage extends StatelessWidget {
  const DetailsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Details')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: _Palette.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _Palette.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: _Palette.violet.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: _Palette.violet.withValues(alpha: 0.35)),
                  ),
                  child: const Text(
                    'PUSH /details',
                    style: TextStyle(
                      color: _Palette.violetSoft,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Icon(Icons.alt_route_rounded, color: _Palette.violetSoft, size: 32),
                const SizedBox(height: 12),
                const Text(
                  'The Routes tab shows how you got here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: _Palette.fg, fontSize: 14),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: _Palette.violet,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(44),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Back to home'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
