// LOGSPY example: real mini-apps plus raw SDK triggers, next to Sentry,
// Talker and Dio.
//
// Run with a LOGSPY server on your network:
//   flutter run --dart-define=LOGSPY_ENABLED=true --dart-define=LOGSPY_SERVER=192.168.1.20:6752
//
// Optional: point Sentry Flutter directly at LOGSPY (drop-in DSN mode):
//   --dart-define=SENTRY_DSN=http://logspy@192.168.1.20:6752/shop
//
// Without the flags LOGSPY stays off and the app runs as normal.
// ignore: deprecated_member_use
import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy_talker/logspy_talker.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'apps/feed_tab.dart';
import 'apps/lab_tab.dart';
import 'apps/prefs_tab.dart';
import 'apps/shop_tab.dart';
import 'client.dart';
import 'demo_actions.dart';
import 'demo_bridge.dart';
import 'demo_targets.dart';
import 'looks/app_theme_look.dart';
import 'looks/embedded_look.dart';
import 'looks/looks.dart';
import 'looks/looks_page.dart';
import 'theme.dart';

export 'client.dart' show client, dio, talker;

// LogSpy.run goes outermost. Sentry, Crashlytics and your own zone go inside.
void main() => LogSpy.run(
  () async {
    LogSpyTalker.attach(talker);
    await SentryFlutter.init(
      (options) => options.dsn = const String.fromEnvironment('SENTRY_DSN'),
      appRunner: () {
        // In the app's zone, so what the actions print and throw is captured.
        registerDemoActions();
        if (demoDevice() != null) initDemoBridge();
        final look = lookFromAddress();
        if (look != null) applyLook(look);
        runApp(const ExampleApp());
      },
    );
  },
  config: demoConfig(),
  // Flutter web has no PlatformDispatcher.onError: hand uncaught async errors
  // to Sentry here. Native platforms need nothing.
  onError: kIsWeb ? (error, stack) => Sentry.captureException(error, stackTrace: stack) : null,
);

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    final base = ThemeData.dark(useMaterial3: true);
    final device = demoDevice();
    final simulatedTop = switch (device) {
      'iphone' => 50.0,
      'android' => 38.0,
      _ => 0.0,
    };

    return ValueListenableBuilder<bool>(
      valueListenable: appIsLight,
      builder:
          (context, light, _) => MaterialApp(
            navigatorKey: rootNavigator,
            title: 'LOGSPY example',
            debugShowCheckedModeBanner: false,
            theme:
                light
                    ? ThemeData(colorSchemeSeed: const Color(0xFF2563EB))
                    : base.copyWith(
                      scaffoldBackgroundColor: AppPalette.bg,
                      colorScheme: const ColorScheme.dark(
                        primary: AppPalette.violet,
                        onPrimary: Colors.white,
                        secondary: AppPalette.violetSoft,
                        surface: AppPalette.card,
                        onSurface: AppPalette.fg,
                        error: AppPalette.red,
                      ),
                      appBarTheme: const AppBarTheme(
                        backgroundColor: AppPalette.bg,
                        foregroundColor: AppPalette.fg,
                        surfaceTintColor: Colors.transparent,
                        elevation: 0,
                      ),
                      navigationBarTheme: NavigationBarThemeData(
                        backgroundColor: AppPalette.card,
                        indicatorColor: AppPalette.violet.withValues(alpha: 0.22),
                        labelTextStyle: WidgetStateProperty.resolveWith(
                          (states) => TextStyle(
                            color:
                                states.contains(WidgetState.selected)
                                    ? AppPalette.violetSoft
                                    : AppPalette.muted,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        iconTheme: WidgetStateProperty.resolveWith(
                          (states) => IconThemeData(
                            color:
                                states.contains(WidgetState.selected)
                                    ? AppPalette.violetSoft
                                    : AppPalette.muted,
                            size: 21,
                          ),
                        ),
                      ),
                      dividerColor: AppPalette.border,
                    ),
            // Adds the floating button and on-device viewer, and reserves safe-area
            // top padding on simulated web demo bezels so neither pages nor the
            // viewer collide with the Dynamic Island or punch-hole.
            builder: (context, child) {
              final mq = MediaQuery.of(context);
              final inner = LogSpy.overlay(context, child);
              if (simulatedTop <= 0) return inner;
              return MediaQuery(
                data: mq.copyWith(padding: mq.padding.copyWith(top: simulatedTop)),
                child: Stack(
                  children: [
                    inner,
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: IgnorePointer(child: DemoStatusBar(isIphone: device == 'iphone')),
                    ),
                  ],
                ),
              );
            },
            navigatorObservers: [LogSpy.navigatorObserver, SentryNavigatorObserver()],
            routes: {
              '/': (_) => const HomePage(),
              '/details': (_) => const DetailsPage(),
              LooksPage.route: (_) => const LooksPage(),
              EmbeddedViewerPage.route: (_) => const EmbeddedViewerPage(),
              '/product': (context) {
                final arg = ModalRoute.of(context)?.settings.arguments;
                final product = arg is ShopProduct ? arg : kShopProducts.first;
                return ProductDetailPage(product: product);
              },
              '/post': (context) {
                final arg = ModalRoute.of(context)?.settings.arguments;
                final post =
                    arg is FeedPost
                        ? arg
                        : const FeedPost(
                          id: 0,
                          title: 'Post',
                          body: 'Logged as a route.',
                          tag: 'logspy',
                        );
                return PostDetailPage(post: post);
              },
            },
          ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = demoHomeTab.value;

  @override
  void initState() {
    super.initState();
    demoHomeTab.addListener(_syncTab);
    if (lookFromAddress()?.id != 'embedded') return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pushNamed(EmbeddedViewerPage.route);
    });
  }

  void _syncTab() {
    if (mounted && _tab != demoHomeTab.value) {
      setState(() => _tab = demoHomeTab.value);
    }
  }

  @override
  void dispose() {
    demoHomeTab.removeListener(_syncTab);
    super.dispose();
  }

  static const List<Widget> _pages = <Widget>[ShopTab(), FeedTab(), PrefsTab(), LabTab()];

  Widget _navIcon(int index, String targetName, IconData iconData, bool selected) {
    final icon = Icon(iconData);
    if (_tab == index && selected) {
      return SizedBox(
        key: DemoTargets.key(targetName),
        width: 48,
        height: 32,
        child: Center(child: icon),
      );
    }
    if (_tab != index && !selected) {
      return SizedBox(
        key: DemoTargets.key(targetName),
        width: 48,
        height: 32,
        child: Center(child: icon),
      );
    }
    return icon;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(bottom: false, child: _pages[_tab]),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppPalette.border))),
        child: NavigationBar(
          height: 64,
          selectedIndex: _tab,
          onDestinationSelected: (index) {
            demoHomeTab.value = index;
            setState(() => _tab = index);
          },
          destinations: <NavigationDestination>[
            NavigationDestination(
              icon: _navIcon(0, 'nav.shop', Icons.storefront_outlined, false),
              selectedIcon: _navIcon(0, 'nav.shop', Icons.storefront_rounded, true),
              label: 'Shop',
            ),
            NavigationDestination(
              icon: _navIcon(1, 'nav.feed', Icons.dynamic_feed_outlined, false),
              selectedIcon: _navIcon(1, 'nav.feed', Icons.dynamic_feed_rounded, true),
              label: 'Feed',
            ),
            NavigationDestination(
              icon: _navIcon(2, 'nav.prefs', Icons.tune_rounded, false),
              selectedIcon: _navIcon(2, 'nav.prefs', Icons.tune_rounded, true),
              label: 'Prefs',
            ),
            NavigationDestination(
              icon: _navIcon(3, 'nav.lab', Icons.science_outlined, false),
              selectedIcon: _navIcon(3, 'nav.lab', Icons.science_rounded, true),
              label: 'Lab',
            ),
          ],
        ),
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
              color: AppPalette.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppPalette.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const TagChip('PUSH /details', color: AppPalette.violetSoft),
                const SizedBox(height: 14),
                const Icon(Icons.alt_route_rounded, color: AppPalette.violetSoft, size: 32),
                const SizedBox(height: 12),
                const Text(
                  'The Routes tab shows how you got here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppPalette.fg, fontSize: 14),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppPalette.violet,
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
