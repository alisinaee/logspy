/// A LOGSPY server address as users type it: `host`, `host:port`,
/// `host[:port]/path` for a server behind a path prefix, optionally with an
/// `http(s)://` prefix.
class ServerAddress {
  /// Creates an address.
  const ServerAddress(this.host, this.port, [this.basePath = '', this.secure = false]);

  /// Host name or IP address, without brackets.
  final String host;

  /// Port, or null when the user gave none.
  final int? port;

  /// Path prefix such as `/logspy`, or empty.
  final String basePath;

  /// Whether it was given as `https://` or `wss://`. The app then uses TLS, as
  /// with `LOGSPY_SSL`.
  final bool secure;

  /// Parses [input]. Returns null when it is empty or not a valid address.
  static ServerAddress? tryParse(String? input) {
    var s = (input ?? '').trim();
    if (s.isEmpty) return null;
    final secure = RegExp('^(https|wss)://', caseSensitive: false).hasMatch(s);
    s = s.replaceFirst(RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://'), '');
    var basePath = '';
    final slash = s.indexOf('/');
    if (slash >= 0) {
      basePath =
          s.substring(slash).replaceFirst(RegExp(r'[?#].*$'), '').replaceFirst(RegExp(r'/+$'), '');
      s = s.substring(0, slash);
    }
    if (s.isEmpty) return null;
    String host;
    int? port;
    if (s.startsWith('[')) {
      final end = s.indexOf(']');
      if (end < 0) return null;
      host = s.substring(1, end);
      final rest = s.substring(end + 1);
      if (rest.startsWith(':')) {
        port = int.tryParse(rest.substring(1));
        if (port == null) return null;
      } else if (rest.isNotEmpty) {
        return null;
      }
    } else {
      final colon = s.lastIndexOf(':');
      if (colon >= 0) {
        host = s.substring(0, colon);
        port = int.tryParse(s.substring(colon + 1));
        if (port == null) return null;
      } else {
        host = s;
      }
    }
    if (host.isEmpty || port != null && (port < 1 || port > 65535)) return null;
    if (!RegExp(r'^[A-Za-z0-9.:_-]+$').hasMatch(host)) return null;
    return ServerAddress(host, port, basePath, secure);
  }

  /// True for IPv4 and IPv6 literals.
  bool get isIpAddress => host.contains(':') || RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(host);

  /// True for a DNS name that iOS App Transport Security does not already
  /// treat as local: not an IP, not `.local`, not a single-label name.
  bool get isNamedHost =>
      !isIpAddress && !host.toLowerCase().endsWith('.local') && host.contains('.');

  /// `host:port` (or `host`) as accepted by `LOGSPY_SERVER`.
  String get hostPort {
    final h = host.contains(':') ? '[$host]' : host;
    return '${port == null ? h : '$h:$port'}$basePath';
  }

  /// Builds a URL for [path] with the given [scheme].
  Uri uri(String scheme, String path, [Map<String, String>? query]) => Uri(
        scheme: scheme,
        host: host,
        port: port,
        path: '$basePath$path',
        queryParameters: query,
      );

  @override
  String toString() => hostPort;
}
