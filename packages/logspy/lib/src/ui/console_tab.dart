// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/config.dart';
import '../model/entries.dart';
import 'export.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

/// The colour of a level's bar.
Color levelColor(LogSpyTheme t, LogSpyLevel level) => switch (level) {
      LogSpyLevel.debug => t.mutedForeground,
      LogSpyLevel.log => t.foreground,
      LogSpyLevel.info => t.info,
      LogSpyLevel.warn => t.warning,
      LogSpyLevel.error => t.destructive,
    };

/// The short name of a level, as on its filter chip.
String levelChipLabel(LogSpyStrings s, LogSpyLevel level) => switch (level) {
      LogSpyLevel.debug => s.chipDebug,
      LogSpyLevel.log => s.chipLog,
      LogSpyLevel.info => s.chipInfo,
      LogSpyLevel.warn => s.chipWarn,
      LogSpyLevel.error => s.chipError,
    };

/// One console line. Tap to expand, long press to start selecting.
class ConsoleTile extends StatefulWidget {
  /// Creates a tile.
  const ConsoleTile({
    super.key,
    required this.entry,
    this.initiallyExpanded = false,
    this.selecting = false,
    this.selected = false,
    this.onLongPress,
    this.onToggleSelect,
  });

  /// The line.
  final LogSpyLogEntry entry;

  /// Show the whole text and the stack from the start.
  final bool initiallyExpanded;

  /// Whether selection mode is on.
  final bool selecting;

  /// Whether this line is selected.
  final bool selected;

  /// Starts selection mode with this line.
  final VoidCallback? onLongPress;

  /// Adds or removes this line while selecting.
  final VoidCallback? onToggleSelect;

  @override
  State<ConsoleTile> createState() => _ConsoleTileState();
}

class _ConsoleTileState extends State<ConsoleTile> {
  late bool _open = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final runtime = context.runtime;
    final s = context.ls;
    final e = widget.entry;
    final color = levelColor(t, e.level);
    final stack = e.stackTrace;
    final hasStack = stack != null && stack.isNotEmpty;
    return Semantics(
      button: true,
      selected: widget.selected,
      child: InkWell(
        onTap: widget.selecting ? widget.onToggleSelect : () => setState(() => _open = !_open),
        onLongPress: widget.onLongPress,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          decoration: BoxDecoration(
            color: widget.selected ? t.accent.withValues(alpha: 0.16) : null,
            border: BorderDirectional(
              start: BorderSide(color: color, width: 4),
              bottom: hairline(t),
            ),
          ),
          padding: const EdgeInsetsDirectional.fromSTEB(10, 8, 12, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.selecting)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8, top: 2),
                  child: Icon(
                    widget.selected ? Icons.check_circle : Icons.radio_button_unchecked,
                    size: 20,
                    color: widget.selected ? t.accentText : t.mutedForeground,
                  ),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          formatClock(runtime, e.time),
                          textDirection: TextDirection.ltr,
                          style: monoStyle(t, size: 11.5, color: t.mutedForeground),
                        ),
                        Text(
                          levelChipLabel(s, e.level).toUpperCase(),
                          style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                        if (e.tag != null) LsPill(e.tag!, color: t.accentText),
                      ],
                    ),
                    const SizedBox(height: 3),
                    SizedBox(
                      width: double.infinity,
                      child: Text(
                        e.text.isEmpty ? s.emptyValue : e.text,
                        textDirection: e.text.isEmpty ? null : TextDirection.ltr,
                        maxLines: _open ? null : 6,
                        overflow: _open ? TextOverflow.visible : TextOverflow.ellipsis,
                        style: monoStyle(t,
                            color: color == t.mutedForeground ? t.mutedForeground : t.foreground),
                      ),
                    ),
                    if (_open && hasStack) ...[
                      const SizedBox(height: 6),
                      Text(s.stack,
                          style: TextStyle(
                              color: t.mutedForeground,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      SizedBox(
                        width: double.infinity,
                        child: Text(
                          stack,
                          textDirection: TextDirection.ltr,
                          style: monoStyle(t, size: 11.5, color: t.mutedForeground),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The Console and Errors lists. [entries] are newest first.
class ConsoleList extends StatelessWidget {
  /// Creates the list.
  const ConsoleList({
    super.key,
    required this.entries,
    required this.emptyText,
    this.expanded = false,
    this.selecting = false,
    this.selected = const {},
    this.onStartSelect,
    this.onToggleSelect,
  });

  /// Lines, newest first.
  final List<LogSpyLogEntry> entries;

  /// Shown when [entries] is empty.
  final String emptyText;

  /// Open every tile from the start.
  final bool expanded;

  /// Whether selection mode is on.
  final bool selecting;

  /// Ids of selected lines.
  final Set<String> selected;

  /// Starts selection with a line.
  final void Function(String id)? onStartSelect;

  /// Toggles a line.
  final void Function(String id)? onToggleSelect;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return LsEmpty(emptyText);
    final bottom = MediaQuery.paddingOf(context).bottom + 16;
    return ListView.builder(
      padding: EdgeInsets.only(bottom: bottom),
      itemCount: entries.length,
      itemBuilder: (context, i) {
        final e = entries[i];
        return ConsoleTile(
          key: ValueKey(e.id),
          entry: e,
          initiallyExpanded: expanded,
          selecting: selecting,
          selected: selected.contains(e.id),
          onLongPress: onStartSelect == null ? null : () => onStartSelect!(e.id),
          onToggleSelect: onToggleSelect == null ? null : () => onToggleSelect!(e.id),
        );
      },
    );
  }
}
