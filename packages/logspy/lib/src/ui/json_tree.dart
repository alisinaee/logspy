// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'widgets.dart';

/// Lightweight collapsible JSON tree viewer built with pure Flutter widgets.
///
/// Nodes up to [initialExpandDepth] start expanded so large payloads stay fast
/// to render. When [query] is non-empty, matching keys/values are highlighted
/// and ancestor branches auto-expand.
class JsonTreeView extends StatefulWidget {
  /// Creates a JSON tree for decoded [data] (a [Map] or [List]).
  const JsonTreeView({
    super.key,
    required this.data,
    this.query = '',
    this.initialExpandDepth = 2,
  });

  /// Decoded JSON object or array.
  final Object? data;

  /// Case-insensitive highlight/expand filter.
  final String query;

  /// Depth expanded on first build.
  final int initialExpandDepth;

  @override
  State<JsonTreeView> createState() => _JsonTreeViewState();
}

class _JsonTreeViewState extends State<JsonTreeView> {
  final Set<String> _expanded = {};
  final Set<String> _collapsed = {};

  bool _isExpanded(String path, int depth, bool hasMatch) {
    if (_collapsed.contains(path)) return false;
    if (_expanded.contains(path)) return true;
    if (widget.query.isNotEmpty && hasMatch) return true;
    return depth < widget.initialExpandDepth;
  }

  void _toggle(String path, bool currentlyExpanded) {
    setState(() {
      if (currentlyExpanded) {
        _expanded.remove(path);
        _collapsed.add(path);
      } else {
        _collapsed.remove(path);
        _expanded.add(path);
      }
    });
  }

  bool _containsQuery(Object? value, String? key, String q) {
    if (q.isEmpty) return false;
    if (key != null && key.toLowerCase().contains(q)) return true;
    if (value is Map) {
      for (final entry in value.entries) {
        if (_containsQuery(entry.value, '${entry.key}', q)) return true;
      }
      return false;
    }
    if (value is List) {
      for (var i = 0; i < value.length; i++) {
        if (_containsQuery(value[i], '[$i]', q)) return true;
      }
      return false;
    }
    return '$value'.toLowerCase().contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.query.trim().toLowerCase();
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [_buildNode(context, widget.data, null, r'$', 0, q)],
      ),
    );
  }

  Widget _buildNode(
    BuildContext context,
    Object? value,
    String? label,
    String path,
    int depth,
    String q,
  ) {
    final t = context.lt;
    final indent = depth * 14.0;

    if (value is Map || value is List) {
      final isMap = value is Map;
      final count = isMap ? value.length : (value as List).length;
      final hasMatch = _containsQuery(value, label, q);
      final expanded = _isExpanded(path, depth, hasMatch);
      final summary = isMap ? '{$count}' : '[$count]';
      final labelMatch = q.isNotEmpty && label != null && label.toLowerCase().contains(q);

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: count == 0 ? null : () => _toggle(path, expanded),
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: EdgeInsets.only(left: indent, top: 2, bottom: 2, right: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    count == 0
                        ? Icons.remove
                        : (expanded ? Icons.expand_more : Icons.chevron_right),
                    size: 16,
                    color: t.mutedForeground,
                  ),
                  if (label != null) ...[
                    Text(
                      '$label: ',
                      style: monoStyle(
                        t,
                        size: 12,
                        weight: FontWeight.w600,
                        color: labelMatch ? t.warning : t.accentText,
                      ),
                    ),
                  ],
                  Text(
                    summary,
                    style: monoStyle(t, size: 12, color: t.mutedForeground),
                  ),
                ],
              ),
            ),
          ),
          if (expanded && count > 0)
            if (isMap)
              for (final entry in value.entries)
                _buildNode(
                  context,
                  entry.value,
                  '${entry.key}',
                  '$path.${entry.key}',
                  depth + 1,
                  q,
                )
            else
              for (var i = 0; i < (value as List).length; i++)
                _buildNode(
                  context,
                  value[i],
                  '[$i]',
                  '$path[$i]',
                  depth + 1,
                  q,
                ),
        ],
      );
    }

    final valueText = value == null
        ? 'null'
        : value is String
            ? '"$value"'
            : '$value';
    final valueColor = value == null
        ? t.mutedForeground
        : value is bool
            ? t.warning
            : value is num
                ? t.info
                : t.success;
    final keyHit = q.isNotEmpty && label != null && label.toLowerCase().contains(q);
    final valHit = q.isNotEmpty && valueText.toLowerCase().contains(q);
    final highlight = keyHit || valHit;

    return Container(
      decoration: highlight
          ? BoxDecoration(
              color: t.warning.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(3),
            )
          : null,
      padding: EdgeInsets.only(left: indent + 18, top: 2, bottom: 2, right: 4),
      child: SelectableText.rich(
        TextSpan(
          style: monoStyle(t, size: 12),
          children: [
            if (label != null)
              TextSpan(
                text: '$label: ',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: keyHit ? t.warning : t.accentText,
                ),
              ),
            TextSpan(
              text: valueText,
              style: TextStyle(color: valueColor),
            ),
          ],
        ),
      ),
    );
  }
}

/// Counts case-insensitive occurrences of [query] inside [text].
int countBodyMatches(String text, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty || text.isEmpty) return 0;
  final haystack = text.toLowerCase();
  var count = 0;
  var offset = 0;
  while (true) {
    final index = haystack.indexOf(q, offset);
    if (index < 0) break;
    count++;
    offset = index + q.length;
  }
  return count;
}
