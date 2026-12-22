// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:logspy/logspy.dart';

import 'app_theme_look.dart';
import 'embedded_look.dart';
import 'looks.dart';

/// "Customize LOGSPY": tap a look to put it on the running overlay.
class LooksPage extends StatelessWidget {
  const LooksPage({super.key});

  static const String route = '/looks';

  void _pick(BuildContext context, Look look) {
    applyLook(look);
    LogSpy.log('LOGSPY look: ${look.id}');
    if (look.id == 'embedded') Navigator.of(context).pushNamed(EmbeddedViewerPage.route);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Customize LOGSPY')),
      body: ValueListenableBuilder<Look>(
        valueListenable: currentLook,
        builder:
            (context, current, _) => ListView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                  child: Text(
                    LogSpy.isEnabled
                        ? 'Tap a look, then try the floating button and the viewer. '
                            'Each one is a small file in lib/looks/.'
                        : 'LOGSPY is off. Run with LOGSPY_ENABLED and LOGSPY_SERVER to try these.',
                    style: TextStyle(color: colors.onSurface, fontSize: 13),
                  ),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                  onPressed: LogSpy.openViewer,
                  icon: const Icon(Icons.terminal_rounded, size: 18),
                  label: const Text('Open the viewer'),
                ),
                const SizedBox(height: 8),
                for (final look in looks) ...[
                  Card(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    child: ListTile(
                      selected: look.id == current.id,
                      leading: Icon(look.icon),
                      title: Text(look.title),
                      subtitle: Text(look.subtitle),
                      trailing: look.id == current.id ? const Icon(Icons.check_circle) : null,
                      onTap: () => _pick(context, look),
                    ),
                  ),
                  if (look.id == 'app-theme' && current.id == 'app-theme')
                    ValueListenableBuilder<bool>(
                      valueListenable: appIsLight,
                      builder:
                          (context, light, _) => SwitchListTile(
                            title: const Text("The app's light theme"),
                            value: light,
                            onChanged: (value) => appIsLight.value = value,
                          ),
                    ),
                ],
              ],
            ),
      ),
    );
  }
}
