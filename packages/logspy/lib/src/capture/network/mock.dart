/// Opt-in mock / fault-injection rule matched against outgoing requests when
/// `LogSpyConfig.allowNetworkMock` is enabled.
class LogSpyMockRule {
  /// Creates a mock rule.
  const LogSpyMockRule({
    required this.id,
    required this.urlContains,
    this.method,
    this.statusCode = 200,
    this.body,
    this.headers = const {},
    this.delayMs = 0,
    this.error,
  });

  /// Parses a rule from JSON (e.g. sent via `/mock add {...}`).
  factory LogSpyMockRule.fromJson(Map<Object?, Object?> json) {
    final url = '${json['urlContains'] ?? ''}'.trim();
    if (url.isEmpty) {
      throw ArgumentError('urlContains is required');
    }
    final rawMethod = json['method'];
    final method =
        rawMethod is String && rawMethod.trim().isNotEmpty ? rawMethod.trim().toUpperCase() : null;
    final rawHeaders = json['headers'];
    final headers = <String, String>{};
    if (rawHeaders is Map) {
      rawHeaders.forEach((k, v) => headers['$k'] = '$v');
    }
    final rawStatus = json['statusCode'];
    final status = rawStatus is num ? rawStatus.toInt() : 200;
    final rawDelay = json['delayMs'];
    final delay = rawDelay is num ? rawDelay.toInt().clamp(0, 30000) : 0;
    return LogSpyMockRule(
      id: '${json['id'] ?? 'm_${DateTime.now().microsecondsSinceEpoch}'}',
      urlContains: url,
      method: method,
      statusCode: status,
      body: json['body']?.toString(),
      headers: headers,
      delayMs: delay,
      error: json['error']?.toString(),
    );
  }

  /// Unique rule identifier.
  final String id;

  /// Substring that the request URL must contain.
  final String urlContains;

  /// Optional HTTP method filter (upper-case). Null matches any method.
  final String? method;

  /// Synthetic HTTP status code to return when [error] is null.
  final int statusCode;

  /// Synthetic response body text.
  final String? body;

  /// Synthetic response headers.
  final Map<String, String> headers;

  /// Optional artificial latency in milliseconds (0..30000).
  final int delayMs;

  /// Optional simulated network failure message.
  final String? error;

  /// Whether this rule matches [reqMethod] and [url].
  bool matches(String reqMethod, Uri url) {
    if (method != null && method != reqMethod.toUpperCase()) return false;
    return url.toString().contains(urlContains);
  }

  /// Wire/JSON representation.
  Map<String, Object?> toJson() => {
        'id': id,
        'urlContains': urlContains,
        if (method != null) 'method': method,
        'statusCode': statusCode,
        if (body != null) 'body': body,
        if (headers.isNotEmpty) 'headers': headers,
        if (delayMs > 0) 'delayMs': delayMs,
        if (error != null) 'error': error,
      };
}

/// In-memory registry of active [LogSpyMockRule]s.
class LogSpyMockRegistry {
  final List<LogSpyMockRule> _rules = [];

  /// Active rules in registration order.
  List<LogSpyMockRule> get rules => List.unmodifiable(_rules);

  /// Adds [rule], replacing any rule with the same [LogSpyMockRule.id].
  void add(LogSpyMockRule rule) {
    _rules
      ..removeWhere((r) => r.id == rule.id)
      ..add(rule);
  }

  /// Removes the rule with [id]. Returns true if found.
  bool remove(String id) {
    final before = _rules.length;
    _rules.removeWhere((r) => r.id == id);
    return _rules.length != before;
  }

  /// Removes all active mock rules.
  void clear() => _rules.clear();

  /// Returns the first rule matching [method] and [url], or null.
  LogSpyMockRule? match(String method, Uri url) {
    for (final rule in _rules) {
      if (rule.matches(method, url)) return rule;
    }
    return null;
  }
}
