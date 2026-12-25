import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'widgets.dart';

/// What a list shows and how far it is scrolled. The viewer keeps it while
/// another tab or a request is open.
class LsListPlace {
  /// The newest entry on show while the list is held. Null follows the newest.
  Object? newest;

  /// How far the list is scrolled.
  double offset = 0;

  /// Ids of entries that were tapped: open, or closed where all start open.
  final Set<String> toggled = {};

  /// Whether the top of the list is in view.
  bool get isAtTop => offset <= 24;
}

/// A list with the newest entry on top that stays as it is while someone
/// reads: once it is scrolled, what comes in waits behind a button. Back at
/// the top it follows the newest again.
class LsNewestFirst<T extends Object> extends StatefulWidget {
  /// Creates the list.
  const LsNewestFirst({
    super.key,
    required this.entries,
    required this.place,
    required this.keyOf,
    required this.itemBuilder,
    this.padding = EdgeInsets.zero,
  });

  /// All entries, newest first.
  final List<T> entries;

  /// Where the list is.
  final LsListPlace place;

  /// A key that is the same for the same entry.
  final LocalKey Function(T entry) keyOf;

  /// Builds the entry at `index` of those that are `shown`.
  final Widget Function(BuildContext context, List<T> shown, int index) itemBuilder;

  /// Space around the entries.
  final EdgeInsets padding;

  @override
  State<LsNewestFirst<T>> createState() => _LsNewestFirstState<T>();
}

class _LsNewestFirstState<T extends Object> extends State<LsNewestFirst<T>> {
  late final ScrollController _scroll = ScrollController(initialScrollOffset: _place.offset)
    ..addListener(_onScroll);
  late bool _away = !_place.isAtTop;
  List<T> _shown = const [];

  LsListPlace get _place => widget.place;

  void _onScroll() {
    _place.offset = math.max(0, _scroll.offset);
    if (!_place.isAtTop) {
      _away = true;
      _place.newest ??= widget.entries.firstOrNull;
    } else if (_away && _scroll.offset <= 0) {
      _away = false;
      setState(() => _place.newest = null);
    }
  }

  void _toTop() {
    setState(() => _place.newest = null);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// How many entries came after the newest one on show.
  int _waiting() {
    final newest = _place.newest;
    if (newest == null) return 0;
    final all = widget.entries;
    final index = all.indexWhere((e) => identical(e, newest));
    if (index >= 0) return index;
    // It has been dropped, or a filter leaves it out by now. What was below it
    // may still be there.
    final present = Set<T>.identity()..addAll(all);
    final next = _shown.where(present.contains).firstOrNull;
    _place.newest = next;
    if (next != null) return all.indexWhere((e) => identical(e, next));
    if (!_place.isAtTop) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _toTop();
      });
    }
    return 0;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final waiting = _waiting();
    final shown = _shown = waiting == 0 ? widget.entries : widget.entries.sublist(waiting);
    Map<Key, int>? indexes;
    return Stack(
      children: [
        Positioned.fill(
          child: ListView.builder(
            controller: _scroll,
            padding: widget.padding,
            itemCount: shown.length,
            // So an entry keeps its state when others come in above it.
            findChildIndexCallback: (key) => (indexes ??= {
              for (final (i, entry) in shown.indexed) widget.keyOf(entry): i,
            })[key],
            itemBuilder: (context, i) => KeyedSubtree(
              key: widget.keyOf(shown[i]),
              child: widget.itemBuilder(context, shown, i),
            ),
          ),
        ),
        if (waiting > 0)
          Positioned(
            top: 4,
            left: 0,
            right: 0,
            child: Center(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  elevation: 4,
                ),
                icon: const Icon(Icons.arrow_upward, size: 16),
                label: Text(context.ui.fill(context.ls.newEntries, {'count': waiting})),
                onPressed: _toTop,
              ),
            ),
          ),
      ],
    );
  }
}
