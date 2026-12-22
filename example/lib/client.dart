import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:logspy/logspy.dart';
import 'package:logspy_dio/logspy_dio.dart';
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

/// Optional `?tab=shop|feed|prefs|lab` index for deep-linking from the demo tour.
int demoInitialTab() {
  if (!kIsWeb) return 0;
  return switch (Uri.base.queryParameters['tab']) {
    'feed' => 1,
    'prefs' => 2,
    'lab' => 3,
    _ => 0,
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
  // `?tracking=on-demand` shows the app waiting for a tester to turn it on.
  final onDemand = kIsWeb && Uri.base.queryParameters['tracking'] == 'on-demand';
  if (title == null && !onDemand) return null;
  return LogSpyConfig.fromEnvironment().copyWith(
    title: title,
    tracking: onDemand ? LogSpyTracking.onDemand : null,
  );
}
