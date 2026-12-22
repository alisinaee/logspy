// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:logspy/logspy.dart';

/// The viewer inside a debug screen of your own, with no floating button.
const LogSpyUi embeddedLook = LogSpyUi(showButton: false);

/// Such a screen.
class EmbeddedViewerPage extends StatelessWidget {
  const EmbeddedViewerPage({super.key});

  static const String route = '/looks/embedded';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Our debug screen')),
      body: const LogSpyViewer(),
    );
  }
}
