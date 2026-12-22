// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:logspy/logspy.dart';

/// The tabs you want, in your order, one of your own, and your own menu items.
const LogSpyUi tabsLook = LogSpyUi(
  tabs: [
    LogSpyTab.network,
    LogSpyTab.custom(
      id: 'flags',
      label: 'Feature flags',
      icon: Icons.flag_outlined,
      builder: _flags,
    ),
    LogSpyTab.console,
    LogSpyTab.errors,
    LogSpyTab.system,
  ],
  menuItems: [
    LogSpyMenuItem(label: 'Log the feature flags', icon: Icons.flag_outlined, onTap: _logFlags),
    LogSpyMenuItem(label: 'Reset the feature flags', icon: Icons.restart_alt, onTap: _resetFlags),
  ],
  hiddenMenuItems: {LogSpyBuiltInItem.details},
);

const Map<String, bool> _defaults = {
  'New checkout': true,
  'Dark product cards': false,
  'Slow network banner': false,
};

/// The app's flags. Anything in the app can listen to them.
final ValueNotifier<Map<String, bool>> featureFlags = ValueNotifier(_defaults);

void _logFlags() => LogSpy.log('Feature flags', data: featureFlags.value);

void _resetFlags() => featureFlags.value = _defaults;

Widget _flags(BuildContext context) {
  return ValueListenableBuilder<Map<String, bool>>(
    valueListenable: featureFlags,
    builder:
        (context, flags, _) => ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            for (final flag in flags.entries)
              SwitchListTile(
                title: Text(flag.key),
                value: flag.value,
                onChanged: (on) => featureFlags.value = {...flags, flag.key: on},
              ),
          ],
        ),
  );
}
