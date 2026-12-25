/// The Lab engine for the web panel, compiled by `tool/gen_settings.dart` to
/// `server/src/generated/lab-engine.js`. JSON text goes in and comes out.
library;

import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:logspy_mcp/src/lab.dart';
import 'package:logspy_mcp/src/rules/capture.dart';
import 'package:logspy_mcp/src/rules/patterns.dart';

String _guard(Object? Function() body) {
  try {
    return jsonEncode({'ok': body()});
  } catch (error) {
    return jsonEncode({'error': '$error'});
  }
}

final List<String> _names = [
  ...LogSpyCapture.defaultRedactedBodyKeys,
  ...LogSpyCapture.defaultRedactedHeaders,
];

Set<LogSpyPattern> _patterns(Object? more) => {
  ...LogSpyCapture.defaultRedactPatterns,
  for (final p in LogSpyPattern.values)
    if (more is List && more.contains(p.id)) p,
};

void main() {
  final engine = JSObject();
  engine['run'] =
      ((JSString input) =>
              _guard(
                () => runLab(jsonDecode(input.toDart) as Map<String, Object?>),
              ).toJS)
          .toJS;
  engine['scenarios'] =
      (() => _guard(() => [for (final s in labScenarios) s.toJson()]).toJS)
          .toJS;
  // For the shared test vectors of every LOGSPY SDK.
  engine['applyPatterns'] =
      ((JSString input) =>
              _guard(() {
                final v = jsonDecode(input.toDart) as Map<String, Object?>;
                return applyPatterns(
                  v['text']! as String,
                  _patterns(v['enable']),
                  _names,
                );
              }).toJS)
          .toJS;
  engine['hideParts'] =
      ((JSString input) =>
              _guard(() {
                final parts = jsonDecode(input.toDart) as List<Object?>;
                const on = LogSpyCapture.defaultRedactPatterns;
                return [
                  for (final p in hideSplitParts(parts, on, _names))
                    p is String ? applyPatterns(p, on, _names) : p,
                ];
              }).toJS)
          .toJS;
  globalContext['logspyLabEngine'] = engine;
}
