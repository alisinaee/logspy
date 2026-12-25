import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:logspy/logspy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../demo_targets.dart';
import '../theme.dart';

/// Bumped when something outside this tab writes a preference.
final ValueNotifier<int> demoPrefsChanged = ValueNotifier(0);

class PrefsTab extends StatefulWidget {
  const PrefsTab({super.key});

  @override
  State<PrefsTab> createState() => _PrefsTabState();
}

class _PrefsTabState extends State<PrefsTab> {
  final TextEditingController _userController = TextEditingController(text: 'Alex');
  bool _betaUi = true;
  bool _analytics = false;
  String _env = 'staging';
  Map<String, Object?> _snapshot = const <String, Object?>{};

  @override
  void initState() {
    super.initState();
    demoPrefsChanged.addListener(_reload);
    DemoTargets.registerTextField(
      'prefs.user_input',
      (value) {
        _userController.value = TextEditingValue(
          text: value,
          selection: TextSelection.collapsed(offset: value.length),
        );
      },
      () => _userController.text,
    );
    unawaited(_load());
  }

  void _reload() => unawaited(_load());

  @override
  void dispose() {
    DemoTargets.unregisterTextField('prefs.user_input');
    demoPrefsChanged.removeListener(_reload);
    _userController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!prefs.containsKey('demo_user')) {
        await prefs.setString('demo_user', 'Alex');
        await prefs.setBool('feature_beta_ui', true);
        await prefs.setBool('analytics_enabled', false);
        await prefs.setString('api_environment', 'staging');
      }
      if (!mounted) return;
      final user = prefs.getString('demo_user') ?? 'Alex';
      _userController.text = user;
      setState(() {
        _betaUi = prefs.getBool('feature_beta_ui') ?? true;
        _analytics = prefs.getBool('analytics_enabled') ?? false;
        _env = prefs.getString('api_environment') ?? 'staging';
        _snapshot = _readSnapshot(prefs);
      });
    } catch (_) {
      // Safe fallback if plugin channel is unavailable in a test.
    }
  }

  Map<String, Object?> _readSnapshot(SharedPreferences prefs) {
    final keys = prefs.getKeys().toList()..sort();
    return <String, Object?>{
      for (final k in keys)
        if (!k.startsWith('logspy.')) k: prefs.get(k),
    };
  }

  Future<void> _saveUser() async {
    final value = _userController.text.trim();
    if (value.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('demo_user', value);
    LogSpy.log('Saved demo_user="$value" to SharedPreferences');
    if (mounted) setState(() => _snapshot = _readSnapshot(prefs));
  }

  Future<void> _setBool(String key, bool value) async {
    setState(() {
      if (key == 'feature_beta_ui') _betaUi = value;
      if (key == 'analytics_enabled') _analytics = value;
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
    LogSpy.log('Toggled $key = $value');
    if (mounted) setState(() => _snapshot = _readSnapshot(prefs));
  }

  Future<void> _setEnv(String env) async {
    setState(() => _env = env);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('api_environment', env);
    LogSpy.log('Switched api_environment = $env');
    if (mounted) setState(() => _snapshot = _readSnapshot(prefs));
  }

  Future<void> _clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    for (final k in prefs.getKeys().toList()) {
      if (!k.startsWith('logspy.')) await prefs.remove(k);
    }
    if (!mounted) return;
    _userController.text = '';
    setState(() {
      _betaUi = false;
      _analytics = false;
      _env = 'staging';
      _snapshot = _readSnapshot(prefs);
    });
    LogSpy.log('Cleared SharedPreferences keys');
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 92),
      children: [
        AppHeaderRow(title: 'LOGSPY Prefs', subtitle: deviceSubtitle('Storage & viewer demo')),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppPalette.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppPalette.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'SharedPreferences inspector',
                style: TextStyle(color: AppPalette.fg, fontSize: 14, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              const Text(
                'Change values here, then open Storage → AppStorage in the panel and tap Refresh.',
                style: TextStyle(color: AppPalette.muted, fontSize: 12),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: DemoTargets.key('prefs.user_input'),
                      controller: _userController,
                      style: const TextStyle(color: AppPalette.fg, fontSize: 14),
                      decoration: InputDecoration(
                        labelText: 'demo_user',
                        labelStyle: const TextStyle(color: AppPalette.muted, fontSize: 12),
                        isDense: true,
                        filled: true,
                        fillColor: AppPalette.raised,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(color: AppPalette.borderStrong),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: DemoTargets.key('prefs.user_save'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppPalette.violet,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(72, 44),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () => unawaited(_saveUser()),
                    child: const Text('Save'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                key: DemoTargets.key('prefs.beta_switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'feature_beta_ui',
                  style: TextStyle(
                    color: AppPalette.fg,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: const Text(
                  'Boolean flag stored locally',
                  style: TextStyle(color: AppPalette.muted, fontSize: 12),
                ),
                value: _betaUi,
                activeThumbColor: AppPalette.violetSoft,
                onChanged: (v) => unawaited(_setBool('feature_beta_ui', v)),
              ),
              SwitchListTile(
                key: DemoTargets.key('prefs.analytics_switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'analytics_enabled',
                  style: TextStyle(
                    color: AppPalette.fg,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: const Text(
                  'Opt-in diagnostics flag',
                  style: TextStyle(color: AppPalette.muted, fontSize: 12),
                ),
                value: _analytics,
                activeThumbColor: AppPalette.violetSoft,
                onChanged: (v) => unawaited(_setBool('analytics_enabled', v)),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Text(
                    'api_environment',
                    style: TextStyle(color: AppPalette.muted, fontSize: 12.5),
                  ),
                  const Spacer(),
                  SegmentedButton<String>(
                    segments: const <ButtonSegment<String>>[
                      ButtonSegment<String>(value: 'staging', label: Text('staging')),
                      ButtonSegment<String>(value: 'production', label: Text('prod')),
                    ],
                    selected: <String>{_env},
                    onSelectionChanged: (set) => unawaited(_setEnv(set.first)),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            const Expanded(child: SectionLabel('Saved keys')),
            TextButton(
              onPressed: () => unawaited(_clearAll()),
              child: const Text('Clear all', style: TextStyle(color: AppPalette.red, fontSize: 12)),
            ),
          ],
        ),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppPalette.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppPalette.border),
          ),
          child:
              _snapshot.isEmpty
                  ? const Text(
                    'No keys saved yet.',
                    style: TextStyle(color: AppPalette.muted, fontSize: 12.5),
                  )
                  : Column(
                    children: [
                      for (final entry in _snapshot.entries)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  entry.key,
                                  style: const TextStyle(
                                    color: AppPalette.violetSoft,
                                    fontFamily: 'monospace',
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              Text(
                                '${entry.value}',
                                style: const TextStyle(
                                  color: AppPalette.fg,
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
        ),
        const SizedBox(height: 16),
        const SectionLabel('On-device viewer & recordings'),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppPalette.violet.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppPalette.violet.withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Inspect everything right on the phone, or tap the floating LS button to upload a recording to the panel.',
                style: TextStyle(color: AppPalette.muted, fontSize: 12.5),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppPalette.violet,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(44),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: LogSpy.openViewer,
                icon: const Icon(Icons.visibility_outlined, size: 18),
                label: const Text('Open on-device viewer'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
