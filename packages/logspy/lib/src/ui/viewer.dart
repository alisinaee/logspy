import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../capture/storage.dart';
import '../core/config.dart';
import '../format/har.dart';
import '../model/entries.dart';
import 'console_tab.dart';
import 'customization.dart';
import 'export.dart';
import 'live_list.dart';
import 'network_detail.dart';
import 'network_tab.dart';
import 'other_tabs.dart';
import 'strings.dart';
import 'theme.dart';
import 'widgets.dart';

/// The viewer's tabs.
enum ViewerTab {
  /// Console lines.
  console,

  /// Requests.
  network,

  /// Navigation.
  routes,

  /// Errors.
  errors,

  /// SharedPreferences.
  storage,

  /// Device facts and LOGSPY messages.
  system,
}

const List<LogSpyTab> _builtInTabs = [
  LogSpyTab.console,
  LogSpyTab.network,
  LogSpyTab.routes,
  LogSpyTab.errors,
  LogSpyTab.storage,
  LogSpyTab.system,
];

ViewerTab? _builtIn(LogSpyTab tab) => tab.isCustom ? null : ViewerTab.values.byName(tab.id);

// A custom tab may use the id of a built-in one.
String _keyOf(LogSpyTab tab) => '${tab.isCustom ? 'custom' : 'logspy'}:${tab.id}';

List<LogSpyTab> _tabsOf(LogSpyUi look) {
  final chosen = look.tabs;
  if (chosen == null || chosen.isEmpty) return _builtInTabs;
  final seen = <String>{};
  return [
    for (final tab in chosen)
      if (seen.add(_keyOf(tab))) tab,
  ];
}

String _tabLabel(LogSpyStrings s, LogSpyTab tab) => switch (_builtIn(tab)) {
      null => tab.label!,
      ViewerTab.console => s.tabConsole,
      ViewerTab.network => s.tabNetwork,
      ViewerTab.routes => s.tabRoutes,
      ViewerTab.errors => s.tabErrors,
      ViewerTab.storage => s.tabStorage,
      ViewerTab.system => s.tabSystem,
    };

/// The on-device log viewer. Full screen on phones, a centred panel on large
/// screens; inside `LogSpyViewer` it fills its parent.
class LogSpyViewerPanel extends StatefulWidget {
  /// Creates the viewer.
  const LogSpyViewerPanel({super.key});

  /// Whether the viewer is a panel above the app on a screen of this [size]. A
  /// phone on its side has the width, but no height to give away.
  static bool isPanelOn(Size size) => size.width >= 720 && size.height >= 480;

  @override
  State<LogSpyViewerPanel> createState() => _LogSpyViewerState();
}

class _LogSpyViewerState extends State<LogSpyViewerPanel> {
  // Null until a tab is tapped: the first one shows.
  String? _tabKey;

  LogSpyTab get _current {
    final tabs = _tabsOf(context.look);
    return tabs.firstWhere((t) => _keyOf(t) == _tabKey, orElse: () => tabs.first);
  }

  // Null on a tab of the app's own.
  ViewerTab? get _tab => _builtIn(_current);
  final TextEditingController _search = TextEditingController();
  LogSpyLevel? _level;
  NetFilter _net = NetFilter.all;
  // Where the list of each tab was left.
  final Map<ViewerTab, LsListPlace> _places = {};
  List<MapEntry<String, String>>? _storage;
  bool _storageLoading = false;
  String? _storageError;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    final scope = LogSpyScope.read(context);
    final requested = scope.ui.takeRequestedTab();
    if (requested != null && _tabsOf(scope.look).any((tab) => _keyOf(tab) == _keyOf(requested))) {
      _tabKey = _keyOf(requested);
    }
    unawaited(_loadStorage());
  }

  @override
  void dispose() {
    _disposed = true;
    _search.dispose();
    super.dispose();
  }

  String get _query => _search.text.trim().toLowerCase();

  LsListPlace _place(ViewerTab tab) => _places[tab] ??= LsListPlace();

  Future<void> _loadStorage() async {
    final runtime = LogSpyScope.read(context).runtime;
    if (!runtime.capture.storage) return;
    setState(() {
      _storageLoading = true;
      _storageError = null;
    });
    try {
      final data = await readStorage(
        redactKeys: runtime.capture.redactBodyKeys,
        redactor: runtime.capture.redactor,
      );
      final raw = data['data'];
      final items = <MapEntry<String, String>>[
        if (raw is List)
          for (final row in raw)
            if (row is Map) MapEntry('${row['name']}', '${row['value']}'),
      ];
      if (_disposed) return;
      setState(() {
        _storage = items;
        _storageLoading = false;
      });
    } catch (error) {
      if (_disposed) return;
      setState(() {
        _storageLoading = false;
        _storageError = plainError(error);
      });
    }
  }

  bool _matches(Iterable<String?> fields) {
    final q = _query;
    if (q.isEmpty) return true;
    return fields.any((f) => f != null && f.toLowerCase().contains(q));
  }

  // Lists below are oldest first, the order exports use. The views reverse.
  List<LogSpyLogEntry> _consoleItems(Iterable<LogSpyLogEntry> all) => [
        for (final e in all)
          if ((_level == null || e.level == _level) && _matches([e.text, e.tag, e.level.name])) e,
      ];

  List<LogSpyLogEntry> _errorItems(Iterable<LogSpyLogEntry> all) => [
        for (final e in all)
          if (_matches([e.text, e.stackTrace, e.tag])) e,
      ];

  List<LogSpyNetworkEntry> _networkItems(
      Iterable<LogSpyNetworkEntry> all, bool Function(LogSpyNetworkEntry) shows) {
    final s = context.ls;
    return [
      for (final e in all)
        if (shows(e) &&
            switch (_net) {
              NetFilter.all => true,
              NetFilter.failed => e.isFailed,
              NetFilter.pending => e.isPending,
            } &&
            _matches([
              e.url.toString(),
              methodText(e),
              e.statusLine,
              statusText(s, e),
              graphqlOperationName(e),
            ]))
          e,
    ];
  }

  List<LogSpyRouteEntry> _routeItems(Iterable<LogSpyRouteEntry> all) => [
        for (final e in all)
          if (_matches([e.name, e.address, e.operation, e.kind])) e,
      ];

  List<MapEntry<String, String>> _storageItems() => [
        for (final e in _storage ?? const <MapEntry<String, String>>[])
          if (_matches([e.key, e.value])) e,
      ];

  String _tabText() {
    final runtime = context.runtime;
    final store = runtime.store;
    switch (_tab) {
      case null:
        return '';
      case ViewerTab.console:
        return consoleText(runtime, _consoleItems(store.logs));
      case ViewerTab.network:
        return networkText(runtime, _networkItems(store.requests, store.showsRequest));
      case ViewerTab.routes:
        return routesText(runtime, _routeItems(store.routes));
      case ViewerTab.errors:
        return consoleText(runtime, _errorItems(store.errors));
      case ViewerTab.storage:
        return storageText(_storageItems());
      case ViewerTab.system:
        final facts = systemText(runtime);
        final messages = diagnosticsText(runtime);
        return [
          if (facts.isNotEmpty) facts,
          if (messages.isNotEmpty) '${context.ls.logspyMessages}:\n$messages',
        ].join('\n\n');
    }
  }

  void _copyTab() {
    final text = _tabText();
    if (text.isEmpty) {
      context.ui.toast(context.ls.nothingToCopy);
      return;
    }
    final name = _tabLabel(context.ls, _current).toLowerCase();
    unawaited(copyText(context, text, context.ui.fill(context.ls.copiedTab, {'name': name})));
  }

  void _downloadTab() {
    final text = _tabText();
    if (text.isEmpty) {
      context.ui.toast(context.ls.nothingToDownload);
      return;
    }
    unawaited(exportToDevice(context.ui, text, part: _tab?.name));
  }

  void _downloadHar() {
    final store = context.runtime.store;
    final items = _networkItems(store.requests, store.showsRequest);
    if (items.isEmpty) {
      context.ui.toast(context.ls.harEmpty);
      return;
    }
    unawaited(exportToDevice(context.ui, buildHar(items), har: true, part: 'network'));
  }

  void _downloadAll() => unawaited(exportToDevice(
        context.ui,
        fullExport(context.runtime, storage: _storage ?? const []),
        part: 'all',
      ));

  void _copyBugReport() {
    final report = markdownBugReport(context.runtime, storage: _storage ?? const []);
    unawaited(copyText(context, report, context.ls.bugReportCopied));
  }

  void _clear() {
    final runtime = context.runtime;
    final ui = context.ui;
    final s = context.ls;
    final snapshot = runtime.store.clearWithUndo();
    setState(_places.clear);
    // An Undo still shown brings back what was cleared before this, too.
    final earlier = ui.toastAction;
    ui
      ..stopSelecting()
      ..toast(
        s.logsCleared,
        actionLabel: s.undo,
        onAction: () {
          runtime.store.restore(snapshot);
          ui.dismissToast();
          earlier?.call();
        },
      );
  }

  void _copySelected() {
    final runtime = context.runtime;
    final ui = context.ui;
    final picked = runtime.store.logs.where((e) => ui.selected.contains(e.id));
    final text = consoleText(runtime, picked);
    ui.stopSelecting();
    if (text.isEmpty) return;
    unawaited(copyText(context, text, context.ls.copiedLines));
  }

  void _setLevel(LogSpyLevel? level) => setState(() {
        _level = level;
        _places.remove(ViewerTab.console);
      });

  void _selectTab(LogSpyTab tab) {
    setState(() => _tabKey = _keyOf(tab));
    context.ui.stopSelecting();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final runtime = context.runtime;
    final ui = context.ui;
    final mq = MediaQuery.of(context);
    final embedded = LogSpyScope.of(context).embedded;
    final wide = !embedded && LogSpyViewerPanel.isPanelOn(mq.size);
    final inner = ListenableBuilder(
      listenable: Listenable.merge([runtime.store, runtime.diagnostics, runtime.changes, ui]),
      builder: (context, _) => _body(context),
    );
    final panel = Material(
      color: t.background,
      clipBehavior: Clip.antiAlias,
      shape: wide
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(corner(t, 16)), side: hairline(t))
          : null,
      child: Padding(
        padding: EdgeInsets.only(
          top: wide ? 0 : mq.padding.top,
          left: wide ? 0 : mq.padding.left,
          right: wide ? 0 : mq.padding.right,
          bottom: wide ? 0 : mq.viewInsets.bottom,
        ),
        child: inner,
      ),
    );
    // What only keeps touches from the app is nothing to read out.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: wide ? ui.closeViewer : () {},
      child: wide
          ? ColoredBox(
              color: scrimColor(t),
              child: Center(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(24, mq.padding.top + 24, 24, mq.padding.bottom + 24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTap: () {},
                      child: panel,
                    ),
                  ),
                ),
              ),
            )
          : panel,
    );
  }

  Widget _body(BuildContext context) {
    final t = context.lt;
    final runtime = context.runtime;
    final ui = context.ui;
    final store = runtime.store;

    final detailId = ui.detailId;
    if (detailId != null) {
      final match = store.requests.where((r) => r.id == detailId);
      if (match.isNotEmpty) {
        return NetworkDetail(
          entry: match.first,
          onBack: () => ui.showDetail(null),
          onClose: ui.closeViewer,
        );
      }
    }

    final consoleItems = _consoleItems(store.logs);
    final errorItems = _errorItems(store.errors);
    final networkItems = _networkItems(store.requests, store.showsRequest);
    final routeItems = _routeItems(store.routes);
    final storageItems = _storageItems();

    final s = context.ls;
    final requested = ui.takeRequestedTab();
    if (requested != null && _tabsOf(context.look).any((tab) => _keyOf(tab) == _keyOf(requested))) {
      _tabKey = _keyOf(requested);
    }
    final current = _current;
    // An app can keep a viewer of its own built while it is hidden. Both are
    // asked first, so that a change of either builds this again.
    // ignore: deprecated_member_use
    final ticking = TickerMode.of(context);
    final visible = Visibility.of(context);
    if (ticking && visible && _builtIn(current) == ViewerTab.errors && store.unseenErrorCount > 0) {
      scheduleMicrotask(store.markErrorsSeen);
    }
    final searching = _query.isNotEmpty;
    // While searching they tell which tabs have the matches.
    final counts = <ViewerTab, int?>{
      ViewerTab.console: searching ? consoleItems.length : store.logs.length,
      ViewerTab.network:
          searching ? networkItems.length : store.requests.where(store.showsRequest).length,
      ViewerTab.routes: routeItems.length,
      ViewerTab.errors: errorItems.length,
      ViewerTab.storage: _storage == null ? null : storageItems.length,
      ViewerTab.system: null,
    };

    final Widget content;
    switch (_builtIn(current)) {
      case null:
        content = _CustomTab(current, key: ValueKey(_keyOf(current)));
      case ViewerTab.console:
        content = ConsoleList(
          entries: consoleItems.reversed.toList(),
          place: _place(ViewerTab.console),
          emptyText: searching || _level != null ? s.consoleNoMatch : s.consoleEmpty,
          selecting: ui.selecting,
          selected: ui.selected,
          onToggleSelect: ui.toggleSelected,
        );
      case ViewerTab.network:
        content = NetworkList(
          entries: networkItems.reversed.toList(),
          place: _place(ViewerTab.network),
          emptyText: searching || _net != NetFilter.all
              ? s.networkNoMatch
              : !kIsWeb && runtime.capture.ioHttpClient
                  ? s.networkEmpty
                  : s.networkEmptyWrapped,
          onOpen: (e) => ui.showDetail(e.id),
        );
      case ViewerTab.routes:
        content = RoutesList(
          entries: routeItems.reversed.toList(),
          place: _place(ViewerTab.routes),
          emptyText: searching ? s.routesNoMatch : s.routesEmpty,
        );
      case ViewerTab.errors:
        content = ConsoleList(
          entries: errorItems.reversed.toList(),
          place: _place(ViewerTab.errors),
          expanded: true,
          emptyText: searching ? s.errorsNoMatch : s.errorsEmpty,
        );
      case ViewerTab.storage:
        content = StorageList(
          items: _storage == null ? null : storageItems,
          loading: _storageLoading,
          error: _storageError,
          enabled: runtime.capture.storage,
          emptyText: searching ? s.storageNoMatch : s.storageEmpty,
          onRefresh: () => unawaited(_loadStorage()),
        );
      case ViewerTab.system:
        content = SystemList(query: _query);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _topBar(t, ui),
        if (!runtime.tracking.value) _trackingOffBanner(t),
        _tabBar(t, counts),
        if (!current.isCustom) _toolbar(t),
        Expanded(child: content),
      ],
    );
  }

  Widget _trackingOffBanner(LogSpyTheme t) => ColoredBox(
        color: t.muted,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(start: 14, end: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(context.ls.trackingOffBanner,
                    style: TextStyle(color: t.foreground, fontSize: 14)),
              ),
              TextButton(
                onPressed: () => context.runtime.setTracking(true),
                child: Text(context.ls.startTracking),
              ),
            ],
          ),
        ),
      );

  Widget _topBar(LogSpyTheme t, LogSpyController ui) {
    final s = context.ls;
    final look = context.look;
    final logo = logoBox(look.logo);
    final searchable = !_current.isCustom;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 4, 4),
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          children: [
            if (logo != null) logo,
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.34),
              child: Semantics(
                header: true,
                child: Text(
                  look.title ?? 'LOGSPY',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: t.accentText,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      // Spacing would break the joins of scripts like Arabic.
                      letterSpacing: ui.rtl ? 0 : 1),
                ),
              ),
            ),
            const SizedBox(width: 12),
            if (!searchable)
              const Spacer()
            else
              Expanded(
                // Desktop's compact density would shrink the field's box to 40 high and top-align it.
                // 13.5 top and bottom: 21 px of text plus 27 px fills the 48 px minimum.
                child: Theme(
                  data: Theme.of(context).copyWith(visualDensity: VisualDensity.standard),
                  child: TextField(
                    controller: _search,
                    onChanged: (_) => setState(_places.clear),
                    style: TextStyle(color: t.foreground, fontSize: 14),
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: s.search,
                      hintStyle: TextStyle(color: t.mutedForeground),
                      isDense: true,
                      filled: true,
                      fillColor: t.muted,
                      constraints: const BoxConstraints(minHeight: 48),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13.5),
                      prefixIcon: Icon(Icons.search, size: 20, color: t.mutedForeground),
                      prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.clear, size: 18),
                              tooltip: s.clearSearch,
                              onPressed: () => setState(() {
                                _search.clear();
                                _places.clear();
                              }),
                            ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(corner(t, 24)),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
              ),
            if (context.runtime.config.allowReports && context.runtime.endpoints.hasServer)
              IconButton(
                key: const ValueKey('logspy-viewer-report-issue'),
                icon: const Icon(Icons.add_a_photo_outlined),
                tooltip: s.reportIssue,
                onPressed: () {
                  final runtime = context.runtime;
                  if (_tab == ViewerTab.errors && runtime.store.errors.isNotEmpty) {
                    runtime.pendingIssueTitle =
                        runtime.store.errors.last.text.split('\n').first.trim();
                  }
                  ui.openSheet(LogSpySheet.reportIssue);
                },
              ),
            if (!LogSpyScope.of(context).embedded)
              IconButton(
                  icon: const Icon(Icons.close), tooltip: s.close, onPressed: ui.closeViewer),
          ],
        ),
      ),
    );
  }

  Widget _tabBar(LogSpyTheme t, Map<ViewerTab, int?> counts) {
    final current = _keyOf(_current);
    return Container(
      decoration: BoxDecoration(border: Border(bottom: hairline(t))),
      child: LsScrollRow(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        children: [
          for (final tab in _tabsOf(context.look))
            _TabButton(
              key: ValueKey(_keyOf(tab)),
              label: _tabLabel(context.ls, tab),
              icon: tab.icon,
              count: counts[_builtIn(tab)],
              alarming: _builtIn(tab) == ViewerTab.errors,
              selected: _keyOf(tab) == current,
              onTap: () => _selectTab(tab),
            ),
        ],
      ),
    );
  }

  Widget _toolbar(LogSpyTheme t) {
    final s = context.ls;
    final ui = context.ui;
    if (ui.selecting && _tab == ViewerTab.console) {
      return Container(
        decoration: BoxDecoration(border: Border(bottom: hairline(t))),
        padding: const EdgeInsetsDirectional.only(start: 14, end: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                ui.fill(s.selectedCount, {'count': ui.selected.length}),
                style: TextStyle(color: t.foreground, fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
            TextButton.icon(
              icon: const Icon(Icons.copy, size: 18),
              label: Text(s.copy),
              onPressed: _copySelected,
            ),
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: s.cancelSelection,
              onPressed: ui.stopSelecting,
            ),
          ],
        ),
      );
    }
    final chips = <Widget>[
      if (_tab == ViewerTab.console) ...[
        LsChip(label: s.filterAll, selected: _level == null, onTap: () => _setLevel(null)),
        for (final level in LogSpyLevel.values)
          LsChip(
            label: levelChipLabel(s, level),
            selected: _level == level,
            color: levelColor(t, level),
            onTap: () => _setLevel(_level == level ? null : level),
          ),
      ],
      if (_tab == ViewerTab.network)
        for (final f in NetFilter.values)
          LsChip(
            label: switch (f) {
              NetFilter.all => s.filterAll,
              NetFilter.failed => s.filterFailed,
              NetFilter.pending => s.filterPending,
            },
            selected: _net == f,
            onTap: () => setState(() {
              _net = f;
              _places.remove(ViewerTab.network);
            }),
          ),
    ];
    final clearable = _tab == ViewerTab.console ||
        _tab == ViewerTab.network ||
        _tab == ViewerTab.routes ||
        _tab == ViewerTab.errors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final actions = <Widget>[
          IconButton(
              icon: const Icon(Icons.copy_all_outlined), tooltip: s.copyAll, onPressed: _copyTab),
          IconButton(
            icon: const Icon(Icons.file_download_outlined),
            tooltip: s.downloadTab,
            onPressed: _downloadTab,
          ),
          IconButton(
              icon: const Icon(Icons.bug_report_outlined),
              tooltip: s.copyBugReport,
              onPressed: _copyBugReport),
          IconButton(
              icon: const Icon(Icons.archive_outlined),
              tooltip: s.downloadAll,
              onPressed: _downloadAll),
          if (_tab == ViewerTab.network)
            IconButton(
              icon: const Icon(Icons.data_object),
              tooltip: s.downloadHar,
              onPressed: _downloadHar,
            ),
          if (clearable)
            IconButton(icon: const Icon(Icons.delete_outline), tooltip: s.clear, onPressed: _clear),
        ];
        if (chips.isNotEmpty && constraints.maxWidth < 560) {
          return Container(
            decoration: BoxDecoration(border: Border(bottom: hairline(t))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LsScrollRow(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                  children: [
                    for (var i = 0; i < chips.length; i++)
                      Padding(
                        padding: EdgeInsetsDirectional.only(end: i == chips.length - 1 ? 0 : 6),
                        child: chips[i],
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(14, 0, 4, 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: actions,
                  ),
                ),
              ],
            ),
          );
        }
        return Container(
          decoration: BoxDecoration(border: Border(bottom: hairline(t))),
          padding: const EdgeInsetsDirectional.only(start: 10, end: 2),
          child: Row(
            children: [
              Expanded(
                child: LsScrollRow(
                  children: [
                    for (final c in chips)
                      Padding(padding: const EdgeInsetsDirectional.only(end: 6), child: c),
                  ],
                ),
              ),
              if (chips.isNotEmpty)
                Container(
                  width: 1,
                  height: 22,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  color: t.border.withValues(alpha: 0.45),
                ),
              ...actions,
            ],
          ),
        );
      },
    );
  }
}

// The button of a tab. It comes into view when its tab is chosen.
class _TabButton extends StatefulWidget {
  const _TabButton({
    super.key,
    required this.label,
    required this.icon,
    required this.count,
    required this.alarming,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData? icon;

  /// How many entries the tab has. Null shows none.
  final int? count;

  /// Whether any entry at all is bad news.
  final bool alarming;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_TabButton> createState() => _TabButtonState();
}

class _TabButtonState extends State<_TabButton> {
  @override
  void initState() {
    super.initState();
    if (widget.selected) _comeIntoView(Duration.zero);
  }

  @override
  void didUpdateWidget(_TabButton old) {
    super.didUpdateWidget(old);
    if (widget.selected && !old.selected) {
      _comeIntoView(MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200));
    }
  }

  // In the middle, so that the tabs next to it show too. Scrollable.ensureVisible
  // would also move the app's page around a LogSpyViewer.
  void _comeIntoView(Duration duration) => WidgetsBinding.instance.addPostFrameCallback((_) {
        final button = mounted ? context.findRenderObject() : null;
        if (button == null) return;
        unawaited(Scrollable.of(context)
            .position
            .ensureVisible(button, alignment: 0.5, duration: duration, curve: Curves.easeOut));
      });

  @override
  Widget build(BuildContext context) {
    final t = context.lt;
    final count = widget.count;
    final color = widget.selected ? t.foreground : t.mutedForeground;
    return Semantics(
      button: true,
      selected: widget.selected,
      child: InkWell(
        onTap: widget.onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                  color: widget.selected ? t.accentText : Colors.transparent, width: 2.5),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 16, color: color),
                const SizedBox(width: 6),
              ],
              Text(
                widget.label,
                style: TextStyle(
                  color: color,
                  fontSize: 14,
                  fontWeight: widget.selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              if (count != null) ...[
                const SizedBox(width: 6),
                Text(
                  '$count',
                  style: TextStyle(
                    color: widget.alarming && count > 0 ? t.destructive : t.mutedForeground,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// A tab of the app's own. What its builder throws stays in the tab.
class _CustomTab extends StatelessWidget {
  const _CustomTab(this.tab, {super.key});

  final LogSpyTab tab;

  @override
  Widget build(BuildContext context) {
    try {
      return tab.builder!(context);
    } catch (error) {
      reportUiError(context.runtime, 'Tab "${tab.id}"', error);
      return LsEmpty(context.ui.fill(context.ls.tabFailed, {'error': plainError(error)}));
    }
  }
}
