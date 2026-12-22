import 'package:shared_preferences/shared_preferences.dart';

import 'last_run_store_base.dart';

export 'last_run_store_base.dart';

/// The web store for [project].
LastRunStore createLastRunStore(String project) => PrefsLastRunStore(project);

/// Local storage through SharedPreferences. Its keys start with `logspy.`, so
/// the Storage view leaves them out.
class PrefsLastRunStore extends LastRunStore {
  /// Creates a store.
  PrefsLastRunStore(this.project);

  /// Keeps projects apart.
  final String project;

  // Local storage is small and shared with the app.
  @override
  int get maxBytes => 256 * 1024;

  String _key(String slot) => 'logspy.run.$project.$slot';

  @override
  Future<String?> read(String slot) async =>
      (await SharedPreferences.getInstance()).getString(_key(slot));

  @override
  Future<void> write(String slot, String text) async {
    await (await SharedPreferences.getInstance()).setString(_key(slot), text);
  }

  @override
  Future<void> delete(String slot) async {
    await (await SharedPreferences.getInstance()).remove(_key(slot));
  }
}
