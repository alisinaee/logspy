// What the demo's guided tour runs from the panel with `/run <name>`. Each does
// what a button in the app does, from whichever tab is open.
import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:logspy/logspy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'apps/prefs_tab.dart';
import 'apps/shop_tab.dart';
import 'client.dart';

/// The app's root navigator, for actions that move between screens.
final GlobalKey<NavigatorState> rootNavigator = GlobalKey<NavigatorState>();

/// Names a made-up user and registers the actions. Does nothing when LOGSPY is
/// off.
void registerDemoActions() {
  LogSpy.identify('demo-1042', traits: const {'name': 'Sara', 'plan': 'pro'});

  LogSpy.addAction('Add to cart', () {
    shopCart.update(kShopProducts.first, 1);
    return '${shopCart.count} in cart';
  });

  LogSpy.addAction('Checkout', () async {
    if (shopCart.count == 0) return 'the cart is empty';
    final response = await dio.post<Object?>(
      '/posts',
      data: jsonEncode({'items': shopCart.count, 'total': shopCart.total}),
      options: Options(
        contentType: 'application/json',
        headers: {'authorization': 'Bearer secret'},
      ),
    );
    shopCart.clear();
    return 'order sent, ${response.statusCode}';
  });

  LogSpy.addAction('Break checkout', () {
    // Uncaught on purpose.
    scheduleMicrotask(() => throw StateError('Payment sheet failed to initialize (demo)'));
    return 'crash thrown';
  });

  LogSpy.addAction('Open product', () {
    final navigator = rootNavigator.currentState;
    if (navigator == null) return 'the app is not on screen';
    final product = kShopProducts.first;
    // Not awaited: it ends only when the page closes.
    unawaited(
      navigator.pushNamed<Object?>('/product', arguments: product).then((added) {
        if (added == true) shopCart.update(product, 1);
      }),
    );
    return null;
  });

  LogSpy.addAction('Go back', () async {
    final popped = await rootNavigator.currentState?.maybePop() ?? false;
    return popped ? null : 'nothing to go back to';
  });

  LogSpy.addAction('Change a setting', () async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString('demo_user') == 'Sara' ? 'Alex' : 'Sara';
    await prefs.setString('demo_user', value);
    LogSpy.log('Saved demo_user="$value" to SharedPreferences');
    demoPrefsChanged.value++;
    return 'demo_user is $value';
  });

  LogSpy.addAction('Open viewer', LogSpy.openViewer);

  LogSpy.addAction('Clear cart', () {
    shopCart.clear();
    LogSpy.log('Cart cleared', level: LogSpyLevel.info);
    return null;
  });
}
