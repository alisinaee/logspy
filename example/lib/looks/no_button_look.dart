// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:logspy/logspy.dart';

/// No floating button: Ctrl+Shift+L on a keyboard, or two fingers held still
/// on the screen, opens the viewer.
const LogSpyUi noButtonLook = LogSpyUi(
  showButton: false,
  openShortcut: SingleActivator(LogicalKeyboardKey.keyL, control: true, shift: true),
  openWithTwoFingerHold: true,
);
