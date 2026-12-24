// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../core/config.dart';
import '../model/entries.dart';
import 'export.dart';
import 'live_list.dart';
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
class ConsoleTile extends StatelessWidget {
  /// Creates a tile.
  const ConsoleTile({
    super.key,
    required this.entry,
    required this.open,
    required this.onTap,
    this.selecting = false,
    this.selected = false,
    this.onLongPress,
  });

  /// The line.
  final LogSpyLogEntry entry;

  /// Show the whole text and the stack.
  final bool open;

  /// Opens or closes the line, or selects it while [selecting].
  final VoidCallback onTap;

  /// Whether selection mode is on.
  final bool selecting;

  /// Whether this line is selected.
  final bool selected;

  /// Starts selection mode with this line.
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final runtime = context.runtime;
    final s = context.ls;
    final e = entry;
    final color = levelColor(t, e.level);
    final stack = e.stackTrace;
    final hasStack = stack != null && stack.isNotEmpty;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          decoration: BoxDecoration(
            color: selected ? t.accent.withValues(alpha: 0.16) : null,
            border: BorderDirectional(
              start: BorderSide(color: color, width: 4),
              bottom: hairline(t),
            ),
          ),
          padding: const EdgeInsetsDirectional.fromSTEB(10, 8, 12, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (selecting)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8, top: 2),
                  child: Icon(
                    selected ? Icons.check_circle : Icons.radio_button_unchecked,
                    size: 20,
                    color: selected ? t.accentText : t.mutedForeground,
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
                        maxLines: open ? null : 6,
                        overflow: open ? TextOverflow.visible : TextOverflow.ellipsis,
                        style: monoStyle(t,
                            color: color == t.mutedForeground ? t.mutedForeground : t.foreground),
                      ),
                    ),
                    if (open && hasStack) ...[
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
class ConsoleList extends StatefulWidget {
  /// Creates the list.
  const ConsoleList({
    super.key,
    required this.entries,
    required this.place,
    required this.emptyText,
    this.expanded = false,
    this.selecting = false,
    this.selected = const {},
    this.onStartSelect,
    this.onToggleSelect,
  });

  /// Lines, newest first.
  final List<LogSpyLogEntry> entries;

  /// Where the list is, and which lines are open.
  final LsListPlace place;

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
  State<ConsoleList> createState() => _ConsoleListState();
}

class _ConsoleListState extends State<ConsoleList> {
  // Nothing may move under a finger that selects, or below a line that was
  // opened to be read.
  void _hold() => widget.place.newest ??= widget.entries.firstOrNull;

  void _letGo() {
    final place = widget.place;
    if (place.isAtTop && place.toggled.isEmpty && !widget.selecting) place.newest = null;
  }

  void _toggle(LogSpyLogEntry entry) => setState(() {
        final toggled = widget.place.toggled;
        if (toggled.remove(entry.id)) {
          toggled.retainAll({for (final e in widget.entries) e.id});
          _letGo();
        } else {
          toggled.add(entry.id);
          if (!widget.expanded) _hold();
        }
      });

  @override
  void didUpdateWidget(ConsoleList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selecting) _hold();
    if (oldWidget.selecting) _letGo();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.entries.isEmpty) return LsEmpty(widget.emptyText);
    final place = widget.place;
    return LsNewestFirst(
      key: ObjectKey(place),
      entries: widget.entries,
      place: place,
      keyOf: (e) => ValueKey(e.id),
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 16),
      itemBuilder: (context, shown, i) {
        final e = shown[i];
        final select = widget.onToggleSelect;
        return ConsoleTile(
          entry: e,
          open: widget.expanded != place.toggled.contains(e.id),
          selecting: widget.selecting,
          selected: widget.selected.contains(e.id),
          onTap: () => widget.selecting && select != null ? select(e.id) : _toggle(e),
          onLongPress: widget.onStartSelect == null ? null : () => widget.onStartSelect!(e.id),
        );
      },
    );
  }
}
