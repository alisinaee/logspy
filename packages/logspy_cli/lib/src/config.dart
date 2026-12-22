import 'dart:convert';
import 'dart:io';

/// The saved default server. Never holds a password.
class Config {
  Config({this.server, this.ssl = false});

  final String? server;
  final bool ssl;

  /// `$XDG_CONFIG_HOME/logspy`, `%APPDATA%\logspy` or `~/.config/logspy`.
  static File? file(Map<String, String> env, {required bool isWindows}) {
    String? set(String key) {
      final v = env[key];
      return v == null || v.isEmpty ? null : v;
    }

    final home = set('HOME') ?? set('USERPROFILE');
    final base =
        set('XDG_CONFIG_HOME') ??
        (isWindows ? set('APPDATA') : null) ??
        (home == null ? null : '$home/.config');
    return base == null ? null : File('$base/logspy/config.json');
  }

  /// Returns an empty config when there is no file. Throws [FormatException]
  /// when the file is not one of ours.
  static Config load(File? file) {
    if (file == null || !file.existsSync()) return Config();
    final json = jsonDecode(file.readAsStringSync());
    if (json is! Map) throw const FormatException('not a JSON object');
    final server = json['server'];
    return Config(
      server: server is String && server.isNotEmpty ? server : null,
      ssl: json['ssl'] == true,
    );
  }

  void save(File file) {
    file.parent.createSync(recursive: true);
    file.writeAsStringSync('${jsonEncode({'server': server, 'ssl': ssl})}\n');
  }
}
