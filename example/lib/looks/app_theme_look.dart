// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:logspy/logspy.dart';

/// LOGSPY takes its colours from the app's own `ColorScheme`, and changes with
/// it.
const LogSpyUi appThemeLook = LogSpyUi(followAppTheme: true);

/// Whether the example app shows its light theme, so you can watch LOGSPY
/// follow.
final ValueNotifier<bool> appIsLight = ValueNotifier(false);
