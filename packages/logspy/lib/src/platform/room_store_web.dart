import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import 'room_store_base.dart';

export 'room_store_base.dart';

/// The web store for [project].
RoomStore createRoomStore(String project) => TabRoomStore(project);

/// Session storage, which belongs to one tab and outlives a reload.
///
/// A duplicated tab gets a copy of it, and two tabs must not share a room. So
/// the text is only there between two pages: [take] removes it, [keep] writes it
/// when the page goes away and removes it if the browser brings the page back.
/// Debug builds also keep it on the page, for a hot restart.
class TabRoomStore extends RoomStore {
  /// Creates a store.
  TabRoomStore(this.project);

  /// Keeps projects apart.
  final String project;

  String _kept = '';
  bool _listening = false;

  String get _key => 'logspy.room.$project.${web.document.baseURI}';

  @override
  Future<String?> take() async {
    final key = _key;
    final text = web.window.sessionStorage.getItem(key);
    web.window.sessionStorage.removeItem(key);
    if (text != null || !kDebugMode) return text;
    final onPage = (globalContext[key] as JSString?)?.toDart;
    return onPage == null || onPage.isEmpty ? null : onPage;
  }

  @override
  Future<void> keep(String text) async {
    _kept = text;
    // A hot restart runs the app again in the same page, where a field of this
    // object would be gone. Release builds have none, and two release apps in
    // one page must not share a room.
    if (kDebugMode) globalContext[_key] = text.toJS;
    if (_listening) return;
    _listening = true;
    web.window.addEventListener('pagehide', ((web.Event _) => _write()).toJS);
    // A page back from the page cache runs again, so the item must go.
    web.window.addEventListener('pageshow', ((web.Event _) => _remove()).toJS);
  }

  void _remove() {
    try {
      web.window.sessionStorage.removeItem(_key);
    } catch (_) {
      // Storage is blocked, so nothing is in it.
    }
  }

  void _write() {
    try {
      if (_kept.isEmpty) {
        web.window.sessionStorage.removeItem(_key);
      } else {
        web.window.sessionStorage.setItem(_key, _kept);
      }
    } catch (_) {
      // Storage is full or blocked; the next page gets a new room.
    }
  }
}
